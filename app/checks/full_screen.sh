#!/usr/bin/env bash
# Check: full screen, as in Chrome, for the Browser panel's page and the Media panel's videos. No window is shown. Full
# screen is a window of its own (FullWindow.qml), never the shell's window. Browser: a page in a file has a button that
# asks for full screen; a real press on it must make the page report full screen, the shell say the browser is full, the
# full screen window ask the desktop for full screen (a frameless window on the shell window's screen, with the shell
# window as its transient parent), the panel be in that window at the screen's size and the page's web view as large as
# it (not the column), the toolbar and the foot go, and a right click on the page open the page's menu as a pop-up whose
# transient parent is the full screen window (Escape to the menu's window, or to the full screen window with the menu open,
# closes the menu and the page stays full); all the while the shell's window
# is not asked to go full screen and keeps its size. Escape through the full screen window must leave: the page reports
# it, the shell is back to none, the full screen window is asked to go and the web view is the column's size again; and the
# same once more, so a second round is not stuck. Media (when ffmpeg is installed to make a video; otherwise "not run"
# and the browser part alone decides): F makes the panel as large as the full screen window with the strip, the toolbar
# and the foot hidden and the button's icon saying "minimize-2"; Escape leaves and the panel is in the column at its old
# size; a real press on the button does the same both ways. The video is never played. Nothing is fetched from the network. The app
# prints nothing. Needs the release build and python3. PANEL_MODE=window runs the browser part with the page in the
# window's own scene (Qt's own path, as when the window is shown). Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.png "$work"/*.json "$KEEP"/ 2>/dev/null; mkdir -p "$KEEP/m"; cp "$work"/m/*.png "$work"/m/*.json "$KEEP/m"/ 2>/dev/null; }; rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/folder" "$work/media-home" "$work/media-folder"
if [ -n "${PANEL_MODE:-}" ]; then
  # A page in the window's scene, in a window that is not shown, is given no frames, and the browser holds back a
  # page's `fullscreenchange` until it has one. So the page's title is not waited for here: the browser's own answer to
  # the request (the page's `engineFull`) is read instead.
  sed "s|OUT|$work|g; s|{ \"waitTitle\": [^}]*}|{ \"wait\": 1500 }|; 2i { \"panelMode\": \"$PANEL_MODE\", \"wait\": 500 }," "$here/full_screen/browser_steps.json" > "$work/steps.json"
else
  sed "s|OUT|$work|g" "$here/full_screen/browser_steps.json" > "$work/steps.json"
fi
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND"' ECTO_BROWSER="file://$here/full_screen/page.html" \
   QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/app.log" 2>&1) || true
mkdir -p "$work/m"
video=$(python3 -I "$here/full_screen/media_steps.py" "$work/m")
if [ "$video" = yes ]; then
  (cd "$work/media-folder" && HOME="$work/media-home" HISTFILE= ECTO_SETTINGS_FILE="$work/media-settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
     ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/m/media_steps.json" timeout 90 "$app" > "$work/media.log" 2>&1) || true
fi
python3 -I - "$work" "$video" "${PANEL_MODE:-}" <<'PYEOF'
import json, sys, pathlib
work, video, mode = pathlib.Path(sys.argv[1]), sys.argv[2] == "yes", sys.argv[3]
withTitle = mode == ""  # see above: with the page in the window's scene the page's title is not read
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
title = lambda name: facts(name).get("title")
def theFull(sf, how, on):
    """What the full screen window and the shell's window must be, while a panel is full (on) and after it."""
    f = sf.get("full") or {}
    stage, screen = f.get("stage"), f.get("screen")
    check(f.get("asked") == (5 if on else 0), f"{how}: the full screen window is asked for {'full screen' if on else 'to go'} (5 or 0), got {f.get('asked')}")
    check(bool(screen) and f.get("size") == screen and stage == screen, f"{how}: the full screen window is the screen's size, got {f.get('size')} and a stage of {stage} on a screen of {screen}")
    check(f.get("transientIsHost") is True and f.get("sameScreen") is True and f.get("frameless") is True and f.get("ground") == "#000000",
          f"{how}: the full screen window is frameless, black, on the shell window's screen, with the shell window as its transient parent, got {f}")
    check(sf.get("visibility") != 5 and sf.get("shellShown") is False and sf.get("shellFrameless") is True,
          f"{how}: the shell's window is never asked to go full screen, got visibility {sf.get('visibility')} shown {sf.get('shellShown')}")
    return stage
# The browser part.
before, full, left, again, againLeft = facts("before"), facts("full"), facts("left"), facts("again"), facts("again-left")
bp, fp, lp = facts("before-page"), facts("full-page"), facts("left-page")
check(title("before-title") == "ready", f"the page is open before the press, got {title('before-title')!r}")
check(before.get("fullPanel") == "" and before.get("fullWanted") is False, f"nothing is full before the press, got {before.get('fullPanel')!r} and {before.get('fullWanted')}")
check(bp.get("toolShown") is True and bp.get("footShown") is True, "the toolbar and the foot show before the press")
check(title("full-title") == "full:true" or not withTitle, f"a real press on the page's button makes the page report full screen, got {title('full-title')!r}")
check(fp.get("engineFull") is True, f"the browser grants the page's request, got {fp.get('engineFull')}")
check(full.get("fullPanel") == "browser", f"the shell says the browser is full, got {full.get('fullPanel')!r}")
check(full.get("fullWanted") is True, f"the shell asks for full screen, got {full.get('fullWanted')}")
for name, sf in (("before", before), ("full", full), ("left", left), ("again", again), ("again-left", againLeft)):
    check(sf.get("window") == before.get("window") and sf.get("column") == before.get("column"), f"{name}: the shell's window and column keep their size, got {sf.get('window')} {sf.get('column')} against {before.get('window')} {before.get('column')}")
theFull(before, "before", False)
window = theFull(full, "full", True)
check(bool(window) and (full.get("browser") or {}).get("size") == window and (full.get("browser") or {}).get("inHost") is True,
      f"the browser panel is in the full screen window and as large as it, got {(full.get('browser') or {}).get('size')} in {window}")
check(bool(window) and fp.get("webSize") == window, f"the page's web view is as large as the whole full screen window, got {fp.get('webSize')} in {window}")
check(fp.get("full") is True and fp.get("toolShown") is False and fp.get("footShown") is False, f"the toolbar and the foot are hidden, got tool {fp.get('toolShown')} foot {fp.get('footShown')}")
check((full.get("browser") or {}).get("takesEscape") is True, "the panel takes Escape while the page is full")
check(fp.get("fullNoteSeen") is True, "the note that Escape leaves is shown when full screen begins")
# A right click on the full page opens the page's menu, a pop-up whose parent is the full screen window; Escape closes the
# menu and the page stays full, whether the key reaches the menu's own window or the full screen window.
m = facts("full-menu")
check(m.get("open") is True and [i.get("key") for i in m.get("items", [])][-7:] == ["back", "forward", "reload", "print", "pdf", "source", "inspect"], f"a right click on the full page opens the page's menu, got {m.get('open')} {m.get('items')}")
check(m.get("parentFull") is True and m.get("parented") is True and m.get("popup") is True, f"the menu is a pop-up whose transient parent is the full screen window, got parentFull {m.get('parentFull')} parented {m.get('parented')} popup {m.get('popup')}")
mc, mcf = facts("full-menu-closed"), facts("full-menu-closed-full")
check(mc.get("open") is False and mc.get("keyboardIn") is False and mc.get("keyboardOut") is True, f"Escape sent to the menu's own window closes it and the keyboard is back at the page, got open {mc.get('open')} in {mc.get('keyboardIn')} out {mc.get('keyboardOut')}")
check(mcf.get("fullPanel") == "browser" and mcf.get("fullWanted") is True, f"and the page is still full after the menu's Escape, got {mcf.get('fullPanel')!r}")
check(facts("full-menu-again").get("open") is True and facts("full-menu-again").get("parentFull") is True, "a second right click opens the menu again over the full page")
ma, maf = facts("full-menu-again-closed"), facts("full-menu-again-closed-full")
check(ma.get("open") is False and maf.get("fullPanel") == "browser" and maf.get("fullWanted") is True,
      f"Escape sent to the full screen window with the menu open closes the menu first and the page stays full, got open {ma.get('open')} full {maf.get('fullPanel')!r}")
check(title("left-title") == "full:false" or not withTitle, f"Escape through the window makes the page leave full screen, got {title('left-title')!r}")
check(lp.get("engineFull") is False, f"and the browser itself leaves full screen, got {lp.get('engineFull')}")
check(left.get("fullPanel") == "" and left.get("fullWanted") is False, f"the shell is back to none after Escape, got {left.get('fullPanel')!r} and {left.get('fullWanted')}")
theFull(left, "after Escape", False); theFull(againLeft, "after the second Escape", False); theFull(again, "the second time", True)
check((left.get("browser") or {}).get("inHost") is False and (left.get("browser") or {}).get("size") == before.get("browserSlot"),
      f"the browser panel is back in the column at its size, got {(left.get('browser') or {}).get('size')} against {before.get('browserSlot')}")
check(lp.get("webSize") == bp.get("webSize") and lp.get("toolShown") is True and lp.get("footShown") is True, f"the web view is the column's size again with the toolbar and the foot, got {lp.get('webSize')} against {bp.get('webSize')}")
check((left.get("browser") or {}).get("takesEscape") is False, "the panel lets Escape through again after full screen")
check((title("again-title") == "full:true" or not withTitle) and again.get("fullPanel") == "browser" and facts("again-page").get("engineFull") is True,
      f"a second press goes full screen again, got {title('again-title')!r} and {again.get('fullPanel')!r}")
check(againLeft.get("fullPanel") == "" and againLeft.get("fullWanted") is False and facts("again-left-page").get("engineFull") is False,
      f"and a second Escape leaves again, got {againLeft.get('fullPanel')!r} and {facts('again-left-page').get('engineFull')}")
# The page's own button leaves too, and so does the desktop closing the full screen window.
third, bleft, closed = facts("third"), facts("button-left"), facts("closed")
check(third.get("fullPanel") == "browser", f"a third press goes full screen, got {third.get('fullPanel')!r}")
check(bleft.get("fullPanel") == "" and bleft.get("fullWanted") is False and facts("button-left-page").get("engineFull") is False and (bleft.get("browser") or {}).get("inHost") is False,
      f"the page's own button leaves full screen and the panel is back in the column, got {bleft.get('fullPanel')!r}, in the full screen window: {(bleft.get('browser') or {}).get('inHost')}")
theFull(bleft, "after the page's button", False)
check(closed.get("fullPanel") == "" and closed.get("fullWanted") is False and facts("closed-page").get("engineFull") is False and (closed.get("browser") or {}).get("inHost") is False,
      f"the desktop closing the full screen window leaves full screen and puts the panel back in the column, got {closed.get('fullPanel')!r}, in the full screen window: {(closed.get('browser') or {}).get('inHost')}")
theFull(closed, "after the window was closed", False)
# The media part.
def mfacts(name):
    try: return json.loads((work / "m" / f"{name}.json").read_text())
    except Exception as e: failures.append(f"media {name}: nothing was written ({e})"); return {}
if video:
    def state(name): return mfacts(name), mfacts(name + "-full")
    mb, sb = state("before")
    check(mb.get("kind") == "video" and mb.get("playing") is False, f"the video is showing and not playing, got {mb.get('kind')!r} playing {mb.get('playing')}")
    check(mb.get("full") is False and mb.get("fullIcon") == "maximize-2" and mb.get("fullButtonShown") is True, f"before: the button offers full screen, got {mb.get('fullIcon')!r} shown {mb.get('fullButtonShown')}")
    check(mb.get("toolShown") is True and mb.get("stripShown") is True and mb.get("footShown") is True, "before: the toolbar, the strip and the foot show")
    check(sb.get("media", {}).get("size") == sb.get("mediaSlot") and sb.get("media", {}).get("inHost") is False, f"before: the panel is in the column, got {sb.get('media')}")
    def isFull(name, how):
        m, sf = state(name)
        win = theFull(sf, how, True)
        check(sf.get("window") == sb.get("window"), f"{how}: the shell's window keeps its size, got {sf.get('window')} against {sb.get('window')}")
        check(sf.get("fullPanel") == "media" and sf.get("fullWanted") is True, f"{how}: the shell says the media is full and the full screen window is asked for, got {sf.get('fullPanel')!r} {sf.get('fullWanted')}")
        check(bool(win) and sf.get("media", {}).get("size") == win and sf.get("media", {}).get("inHost") is True, f"{how}: the panel is as large as the full screen window, got {sf.get('media', {}).get('size')} in {win}")
        check(m.get("full") is True and m.get("fullIcon") == "minimize-2", f"{how}: the button's icon says to leave, got {m.get('fullIcon')!r}")
        check(m.get("toolShown") is False and m.get("stripShown") is False and m.get("footShown") is False, f"{how}: the toolbar, the strip and the foot are hidden, got {m.get('toolShown')} {m.get('stripShown')} {m.get('footShown')}")
        stage, t = m.get("stage") or [0] * 4, m.get("transportAt") or [0] * 4
        check(bool(win) and stage[0] == 0 and stage[1] == 0 and stage[2] == win[0] and t[0] == 0 and t[2] == win[0] and t[1] + t[3] == win[1] and stage[1] + stage[3] == t[1],
              f"{how}: the stage and the transport fill the panel, got stage {stage} transport {t} in {win}")
        check(m.get("videoBoxAt") == [0, 0, stage[2], stage[3]], f"{how}: the video has no margins, got {m.get('videoBoxAt')} on a stage of {stage[2:]}")
    def isBack(name, how):
        m, sf = state(name)
        check(sf.get("fullPanel") == "" and sf.get("fullWanted") is False, f"{how}: full screen is over, got {sf.get('fullPanel')!r} {sf.get('fullWanted')}")
        theFull(sf, how, False)
        check(sf.get("window") == sb.get("window"), f"{how}: the shell's window is the size it was, got {sf.get('window')} against {sb.get('window')}")
        check(sf.get("media", {}).get("inHost") is False and sf.get("media", {}).get("size") == sb.get("mediaSlot") == sb.get("media", {}).get("size"),
              f"{how}: the panel is back in the column at its old size, got {sf.get('media', {}).get('size')} against {sb.get('media', {}).get('size')}")
        check(m.get("fullIcon") == "maximize-2" and m.get("toolShown") is True and m.get("stripShown") is True and m.get("footShown") is True, f"{how}: the button, the toolbar, the strip and the foot are back, got {m.get('fullIcon')!r}")
    isFull("f-full", "F"); isBack("esc-left", "Escape"); isFull("button-full", "the button"); isBack("button-left", "the button again")
    mlog = [x for x in (work / "media.log").read_text().splitlines() if x.strip()]
    check(not mlog, "the media run printed messages: " + " | ".join(mlog[:4]))
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")
       and "mime_util_xdg.cc" not in x]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a page's full screen button, Escape, its own button and the window's closing, and a video's F, Escape and button, move the panel into a full screen window of its own and give it back, and the shell's window is never touched" + ("" if video else "; no ffmpeg, so the Media part was not run"))
PYEOF
