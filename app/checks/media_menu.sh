#!/usr/bin/env bash
# Check: the Media panel's menu, and what its foot says when the desktop opens nothing. The secondary button is
# pressed on the stage through the real window (the window is never shown). It fails unless: with nothing showing no
# menu opens; on a picture the window's own menu (a pop-up whose transient parent is the window) offers "Open in your
# viewer" and "Copy the file's path" and nothing else; copying keeps the picture's path (never the desktop's
# clipboard: a check's copies are kept) and the foot says so; the desktop made to refuse the open (a check opens
# nothing outside the app) is told in the foot, from the menu and from the button at the bar's end, and an open it
# takes clears the words; on a video (when ffmpeg can make one) the menu also offers "Full screen", which puts the
# panel in the full screen window, and there, with that window as the menu's parent, "Leave full screen" gives it
# back. The app prints nothing. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
video=$(python3 -I "$here/media_menu/steps.py" "$work")
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" "$video" <<'PYEOF'
import json, sys, pathlib
work, video = pathlib.Path(sys.argv[1]), sys.argv[2] == "yes"
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
names = lambda m: [i.get("name") for i in m.get("items", [])]
still = f"file://{work}/still.png"
check(facts("empty").get("open") is False, "with nothing showing the secondary button opens no menu")
m = facts("picture-menu")
check(m.get("open") is True and names(m) == ["Open in your viewer", "Copy the file's path"], f"on a picture the menu offers opening and copying the path, got {names(m)}")
check(m.get("popup") is True and m.get("parented") is True and m.get("parentFull") is False, f"it is the window's own menu, a pop-up with the window as its transient parent, got popup {m.get('popup')} parented {m.get('parented')} full {m.get('parentFull')}")
c = facts("copied")
check(c.get("copied") == f"{work}/still.png", f"Copy the file's path keeps the file's path, got {c.get('copied')!r}")
check(c.get("notice") == "Copied the path of this picture." and "Copied the path" in c.get("foot", ""), f"the foot says the path was copied, got {c.get('notice')!r} and {c.get('foot')!r}")
check(facts("after-copy").get("open") is False, "a choice closes the menu")
r = facts("refused-menu")
check(r.get("openedOutside") == still and r.get("notice") == "The desktop did not open this picture in a program.", f"a refused open from the menu is told in the foot, got {r.get('openedOutside')!r} and {r.get('notice')!r}")
check(r.get("foot") == "The desktop did not open this picture in a program.", f"and the foot shows it, got {r.get('foot')!r}")
o = facts("opened-button")
check(o.get("openedOutside") == still and o.get("notice") == "", f"an open the desktop takes, from the button, asks for the picture's file and clears the words, got {o.get('openedOutside')!r} and {o.get('notice')!r}")
b = facts("refused-button")
check(b.get("notice") == "The desktop did not open this picture in a program.", f"a refused open from the button is told in the foot, got {b.get('notice')!r}")
if video:
    v = facts("video-menu")
    check(names(v) == ["Open in your player", "Copy the file's path", "Full screen"], f"on a video the menu also offers full screen, got {names(v)}")
    check(facts("full").get("fullPanel") == "media" and facts("full").get("full", {}).get("asked") == 5, f"Full screen puts the panel in the full screen window, got {facts('full').get('fullPanel')!r}")
    f = facts("full-menu")
    check(names(f) == ["Open in your player", "Copy the file's path", "Leave full screen"] and f.get("parentFull") is True, f"in full screen the menu offers leaving, with the full screen window as its parent, got {names(f)} parentFull {f.get('parentFull')}")
    check(facts("left").get("fullPanel") == "", f"Leave full screen gives the panel back, got {facts('left').get('fullPanel')!r}")
log = [x for x in (work / "run.log").read_text().splitlines() if x.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the Media panel's secondary button opens the window's menu (open, copy the path, full screen), and a refused open is told in the foot" + ("" if video else "; no ffmpeg, so no video"))
PYEOF
