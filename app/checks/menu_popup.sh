#!/usr/bin/env bash
# Check: a menu is a pop-up of the desktop, a window of its own, and not a part of the window it was asked from. A
# menu asked for near the window's right and bottom edges is made a window with the pop-up flag and the window as its
# transient parent; it keeps its whole size, and is placed where it was asked for, past the window's edge, instead of
# being pushed back inside; the arrow keys move over the rows that can be done (they are sent as real key
# events to the pop-up's own window, so its own key handling answers); Escape closes it and gives the keyboard back to
# where it was (taken away from there while the menu is open, so the close is what is seen to give it back). The menu of the button that adds a panel (a heading, rows with glyphs and notes) is
# the same part, wider. The pop-up's window is kept and never shown (the main window is not shown either), so what
# the desktop does with a real pop-up (its grab, a press outside, where the compositor puts it) is not proven here.
# Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/menu_popup/steps.json" > "$work/steps.json"
mkdir -p "$work/home"
(cd "$work" && HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" \
   QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 60 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def names(m): return [i.get("name") for i in m.get("items", [])]
check(facts("before-press").get("open") is True and facts("pressed-away").get("open") is False, f"a press with the primary button elsewhere in the window closes the menu, got open {facts('pressed-away').get('open')}")
for name in ("inside", "near", "panels"):
    m = facts(name)
    check(m.get("open") is True, f"{name}: the menu opens, got {m.get('open')}")
    check(m.get("ownWindow") is True and m.get("popup") is True, f"{name}: the menu is a window of its own with the pop-up flag, got {m.get('ownWindow')} and {m.get('popup')}")
    check(m.get("parented") is True, f"{name}: the window it was asked from is the pop-up's transient parent")
    check(m.get("shownOnDesktop") is False, f"{name}: a run of checks never shows the pop-up on the desktop")
    check(m.get("window") == [m.get("width"), m.get("height", 0)], f"{name}: the pop-up window is the card and nothing more (the shadow is the desktop's), got {m.get('window')} for {m.get('width')} by {m.get('height')}")
    check(all(abs(a - b) < 1 for a, b in zip(m.get("place", [0, 0]), m.get("asked", [9, 9]))), f"{name}: the menu is placed where it was asked for, not moved, got {m.get('place')} for {m.get('asked')}")
i = facts("inside")
check(names(i) == ["Copy", "Paste"] and i.get("width") == 208 and i.get("keyboardIn") is True, f"the terminal's menu offers Copy and Paste at 208 wide with the keyboard in the pop-up, got {names(i)}, {i.get('width')}, {i.get('keyboardIn')}")
check(facts("arrowed").get("at") == 1, f"Down goes to the first row that can be done (Copy is off), got {facts('arrowed').get('at')}")
check(facts("away").get("open") is True and facts("away").get("keyboardOut") is False, f"with the keyboard taken away from the window the menu was asked from, the menu holds it and the window does not, got {facts('away').get('keyboardOut')}")
e = facts("escaped")
check(e.get("open") is False, "Escape closes the menu")
check(e.get("keyboardIn") is False and e.get("keyboardOut") is True, f"and the keyboard leaves the pop-up for where it was asked from (taken away while the menu was open, so the close is what gives it back), got in {e.get('keyboardIn')} out {e.get('keyboardOut')}")
check(i.get("parentFull") is False, f"a menu asked from the shell's window does not have the full screen window as its parent, got {i.get('parentFull')}")
n = facts("near")
room = n.get("room", [0, 0]); place = n.get("place", [0, 0])
check(abs(place[0] - (room[0] - 20)) < 1.5 and abs(place[1] - (room[1] - 20)) < 1.5, f"asked 20 pixels from the window's right and bottom edges, the menu is at {place} in a window of {room}")
check(n.get("width") == 208 and n.get("height", 0) >= 68, f"the menu keeps its whole size at the edge, got {n.get('width')} by {n.get('height')}")
check(place[0] + n.get("width", 0) > room[0] + 100 and place[1] + n.get("height", 0) > room[1] + 30, f"the menu passes the window's right and bottom edges instead of being pushed inside, got right edge {place[0] + n.get('width', 0)} of {room[0]} and foot {place[1] + n.get('height', 0)} of {room[1]}")
p = facts("panels")
check(p.get("head") == "Add a panel" and p.get("width") == 300 and len(p.get("items", [])) >= 3, f"the plus's menu is the same part with its heading and notes, wider, got {p.get('head')!r} {p.get('width')} {names(p)}")
check(facts("panels-closed").get("open") is False, "Escape closes the plus's menu too")
check(facts("probe") == ["a:closed", "b:chosen:one", "b:closed", "c:closed", "d:closed"],
      f"a menu tells its asker it closed: after Escape, after a choice (after the choice is told, once), when another menu opens over it, and when that one closes, got {facts('probe')}")
check(facts("reopened").get("open") is True, "a menu asked for while another is open is open")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a menu is a pop-up window of its own with the window as transient parent, keeps its whole size and is placed past the window's edge where asked, takes the arrow keys, and Escape closes it and returns the keyboard")
PYEOF
