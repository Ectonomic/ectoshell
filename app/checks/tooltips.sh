#!/usr/bin/env bash
# Check: the name of every control that is only an icon. A run of the app opens each panel and the settings, and the
# driver walks each window's items for a control with an icon, a press area and no words and no picture: it fails
# unless every one has a tooltip (the part is Tooltip.qml; the names come from the controls themselves). The source is
# read too: every `IconButton` in a QML file must be given a `tip`, so a button that is shown only by a rare state, such
# as a block's buttons, is caught too. Then the real pointer is moved onto controls through the window (which is never
# shown): nothing shows before the delay of 600 milliseconds, after it the control's name and shortcut show in a window
# of their own (a tooltip window with the app's window as its transient parent, drawn at 12 pixels, under the control or
# over it, inside the window's width), the pointer over a button is a hand, a press puts the tooltip away and it stays away
# while the pointer stays (on a button that is on), and leaving puts it away. The Browser toolbar's Back, Forward and
# Reload give their shortcuts (Alt Left, Alt Right, F5); a button that is switched off (Reload with no page) still shows
# its name and shortcut on a rest, and a press on it leaves the tooltip as it was. Uses no Claude Code; the person's settings are not touched. Needs the
# release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
video=$(python3 -I "$here/tooltips/steps.py" "$work")
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND"' ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" "$here/../ectoshell/qml" "$video" <<'PYEOF'
import json, sys, pathlib, re
work, qml, video = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3] == "yes"
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}

# Every IconButton in the source is given a name.
for path in sorted(qml.glob("*.qml")):
    if path.name == "IconButton.qml": continue
    text = path.read_text()
    for found in re.finditer(r"\bIconButton\s*\{", text):
        depth, i, quote = 1, found.end(), None
        while depth and i < len(text):
            c = text[i]
            if quote:
                if c == "\\": i += 1
                elif c == quote: quote = None
            elif c in "\"'": quote = c
            elif c == "{": depth += 1
            elif c == "}": depth -= 1
            i += 1
        body = text[found.end():i]
        line = text.count("\n", 0, found.start()) + 1
        check(re.search(r"\btip\s*:", body), f"{path.name}:{line}: an IconButton with no `tip`")

# Every control in a window that is only an icon has a tooltip.
seen = {}
for name in ["base"] + (["media-video"] if video else []) + ["media", "browser", "chart", "changes", "processes", "settings"]:
    f = facts(f"controls-{name}")
    for where in ("main", "settings"):
        got = f.get(where) or {"tips": [], "bare": []}
        for one in got["bare"]:
            check(False, f"with the {name} panel open, {where} window: a control that is only an icon, a press area and no words has no tooltip: {one}")
        for tip in got["tips"]:
            seen[tip["text"]] = tip["keys"]
check(len(seen) >= 20, f"the windows' tooltips were found by the walk, got {len(seen)}: {sorted(seen)}")
check(seen.get("New shell") == "Ctrl Shift T", f"the rail's plus gives its shortcut, got {seen.get('New shell')!r}")

# Moving the pointer onto each control.
def ask(words, where, name, keys=None):
    early, shown = facts(f"{name}-early"), facts(name)
    check(early.get("open") is None, f"{name}: nothing shows before the delay, got {early.get('open')}")
    o = shown.get("open")
    if not o:
        check(False, f"{name}: after the delay the tooltip of {words!r} shows, got nothing"); return
    check(o.get("text") == words, f"{name}: it says {words!r}, got {o.get('text')!r}")
    if keys is not None: check(o.get("keys") == keys, f"{name}: it gives the shortcut {keys!r}, got {o.get('keys')!r}")
    check(o.get("ownWindow") is True and o.get("tooltip") is True and o.get("parented") is True, f"{name}: it is a window of its own, a tooltip window, with the app's window as its transient parent, got {o}")
    check(o.get("size12") == 12, f"{name}: its words are 12 pixels, got {o.get('size12')}")
    check(o.get("shownOnDesktop") is False, f"{name}: a run of checks keeps the window hidden, got {o.get('shownOnDesktop')}")
    x, y = o["place"]; w, h = o["size"]; cx, cy, cw, ch = o["control"]; room = o["room"]
    check(x >= 0 and x + w <= room[0], f"{name}: it is inside the window's width, got x {x} width {w} in {room[0]}")
    check(y >= cy + ch or y + h <= cy, f"{name}: it does not cover its control, got y {y}..{y + h} over the control's {cy}..{cy + ch}")
    check(abs((x + w / 2) - (cx + cw / 2)) <= 4 or abs(x - 4) < 2 or abs(x + w - (room[0] - 4)) < 2, f"{name}: it is centered on the control unless the window's edge is near, got the middle {x + w / 2} of the control's {cx + cw / 2}")
    # (A control that cannot be used just now keeps the arrow.)
    check(shown.get("cursor") == (13 if o.get("enabled") else 0), f"{name}: the pointer over the control is a hand, or an arrow where it is switched off, got shape {shown.get('cursor')} for a control that is {'on' if o.get('enabled') else 'off'}")
asks = [("Settings", "main", "settings", ""), ("New shell", "main", "plus", "Ctrl Shift T"), ("Fold the shells", "main", "rail", ""), ("Fold the side panels", "main", "column", ""),
        ("Minimize", "main", "minimize", ""), ("Maximize", "main", "maximize", ""), ("Close", "main", "close", ""), ("Close panel", "main", "tab", ""), ("Add a panel", "main", "add", ""),
        ("Close", "settings", "settings-close", ""), ("Previous", "main", "media-previous", "Left"), ("Zoom in", "main", "media-zoom", ""), ("Point at something for Claude", "main", "media-point", ""),
        ("Back", "main", "back", "Alt Left"), ("Forward", "main", "forward", "Alt Right"), ("Reload", "main", "reload", "F5"), ("Open in your browser", "main", "browser-open", "")]
if video: asks += [("Full screen", "main", "media-full", "F"), ("One frame on", "main", "media-frame", "")]
for words, where, name, keys in asks:
    if name != "settings-close": ask(words, where, name, keys)
# (The settings window's own close is looked for in the settings window's pointer events.)
c = facts("settings-close")
check(c.get("open") and c["open"].get("text") == "Close" and c["open"].get("parented") is True, f"the settings window's close button has a tooltip, got {c.get('open')}")
b, a, later = facts("pressed-before"), facts("pressed-after"), facts("pressed-later")
check(b.get("open") and b["open"].get("text") == "Previous" and b["open"].get("enabled") is True, f"the tooltip of a button that is on shows before the press, got {b.get('open')}")
check(a.get("open") is None and later.get("open") is None, f"a press puts it away and it stays away while the pointer stays, got {a.get('open')} then {later.get('open')}")
# A button that is switched off (Reload on a Browser with no page): its name shows on a rest, and a press on it leaves the
# tooltip as it was.
ob, oa = facts("off-before"), facts("off-after")
check(ob.get("open") and ob["open"].get("text") == "Reload" and ob["open"].get("keys") == "F5" and ob["open"].get("enabled") is False, f"a button that is off still shows its name and shortcut when the pointer rests on it, got {ob.get('open')}")
check(oa.get("open") == ob.get("open") and oa.get("cursor") == ob.get("cursor"), f"a press on a button that is off leaves its tooltip and the pointer as they were, got {oa.get('open')} after {ob.get('open')}")
lb, la = facts("left-before"), facts("left-after")
check(lb.get("open") and la.get("open") is None, f"leaving the control puts it away, got {lb.get('open')} then {la.get('open')}")
# (The browser engine's own three lines at start-up and when the panels open are the only messages allowed.)
allowed = ("DevTools listening", "GBM is not supported", "mime.cache")
log = [l for l in (work / "run.log").read_text().splitlines() if l.strip() and not any(a in l for a in allowed)]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: every icon-only control has a tooltip; after the delay it shows the control's name and shortcut in a window of its own over the app's, a press or leaving puts it away, and the pointer over a button is a hand")
PYEOF
