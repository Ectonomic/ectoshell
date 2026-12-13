#!/usr/bin/env bash
# Check: where a menu hangs from, and what the program asks of the desktop so that a menu with no room below turns over.
# A program on Wayland is not told where its windows stand, so a menu is placed as a rectangle of its parent window and
# which way it grows from it, and the compositor flips it above the rectangle where the screen ends. This check cannot
# see the compositor (the windows are never shown); it reads what the app asks of it, from the properties Qt's Wayland
# plugin reads on the pop-up's window (`_q_waylandPopupAnchorRect`, `_q_waylandPopupAnchor`, `_q_waylandPopupGravity`,
# `_q_waylandPopupConstraintAdjustment`). It fails unless: a menu at the pointer asks for a one pixel rectangle at the
# pointer, anchored at its top left, growing down and to the right, turned over in y and slid in x (and y, where it
# fits neither way); a menu that hangs from a control asks for the control's rectangle, anchored at its bottom left,
# and the menu is placed where it was asked, under it; a rule with no words is a line with a few pixels about it
# (9 pixels) and one with words is the 34 it was; and, with the program's own placing switched on in a room of the
# window's size (where the desktop does not do it), a menu with room below stays under the control or the pointer and
# one without turns over to open above it, kept on the screen. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/menu_place/steps.json" > "$work/steps.json"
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
TOP, LEFT, RIGHT, BOTTOM = 1, 2, 4, 8
SLIDE_X, SLIDE_Y, FLIP_Y = 1, 2, 8
GROWS_DOWN_RIGHT = BOTTOM | RIGHT
ADJUST = FLIP_Y | SLIDE_X | SLIDE_Y
near = lambda a, b, by=1.5: len(a) == len(b) and all(abs(x - y) <= by for x, y in zip(a, b))
# A menu at the pointer.
m = facts("point")
p = m.get("placement") or {}
check(m.get("open") is True, "a menu at the pointer opens")
check(near(p.get("rect", [0, 0, 0, 0]), [m.get("asked", [0, 0])[0], m.get("asked", [0, 0])[1], 1, 1]), f"a menu at the pointer asks for a one pixel rectangle at the pointer, got {p.get('rect')} for {m.get('asked')}")
check(p.get("anchor") == TOP | LEFT and p.get("gravity") == GROWS_DOWN_RIGHT, f"it hangs from the point's top left and grows down and to the right, got anchor {p.get('anchor')} gravity {p.get('gravity')}")
check(p.get("adjustment") == ADJUST, f"the compositor may turn it over in y and slide it in x and y, got {p.get('adjustment')}")
check(m.get("shownOnDesktop") is False, "a run of checks never shows the pop-up on the desktop")
# A menu that hangs from a control, with room and near the window's foot.
for name, where in (("control-top", "top"), ("control-foot", "foot")):
    c = facts(name); p = c.get("placement") or {}; h = c.get("hangs", [0, 0, 0, 0])
    check(c.get("open") is True and h[2] == 120 and h[3] == 30, f"{where}: the menu hangs from a control of 120 by 30, got {h}")
    check(near(p.get("rect", [0, 0, 0, 0]), h), f"{where}: it asks for the control's own rectangle, got {p.get('rect')} for the control at {h}")
    check(p.get("anchor") == BOTTOM | LEFT and p.get("gravity") == GROWS_DOWN_RIGHT and p.get("adjustment") == ADJUST, f"{where}: anchored at the control's bottom left, growing down and to the right, turned over where there is no room, got {p}")
    check(near(c.get("asked", [0, 0]), [h[0], h[1] + h[3] + 4]), f"{where}: asked for under the control's foot (a gap of 4), got {c.get('asked')} for {h}")
    check(near(c.get("place", [0, 0]), c.get("asked", [9, 9])), f"{where}: on Wayland the menu's window is placed where it was asked, the desktop does the turning over, got {c.get('place')}")
    check(c.get("placeSelf") is False, f"{where}: on Wayland the program does not place it itself, got {c.get('placeSelf')}")
# Rules: a line with no words is 9 pixels, one with words 34.
tops = facts("control-top").get("rowTops", [])
check(len(tops) == 5 and tops[1] - tops[0] == 30 and tops[2] - tops[1] == 9 and tops[3] - tops[2] == 30 and tops[4] - tops[3] == 34,
      f"a rule with no words is a line 9 pixels tall between two rows and not an empty row, and a rule with words is still 34, got row tops {tops}")
# The program's own placing, in a room of the window's size.
room = facts("own-point").get("room", [0, 0])
o = facts("own-point")
check(o.get("placeSelf") is True, "the program's own placing is on for these")
check(o.get("place", [0, 0])[1] + o.get("height", 0) <= o.get("asked", [0, 0])[1] + 0.5 and o.get("place", [0, 0])[1] >= 4,
      f"a menu at the pointer 20 pixels from the window's foot turns over and opens above the pointer, got top {o.get('place')} height {o.get('height')} for the pointer at {o.get('asked')} in a window of {room}")
t = facts("own-top")
check(near(t.get("place", [0, 0]), t.get("asked", [9, 9])), f"a menu with room below stays under its control, got {t.get('place')} for {t.get('asked')}")
f = facts("own-foot"); h = f.get("hangs", [0, 0, 0, 0])
check(f.get("place", [0, 0])[1] + f.get("height", 0) <= h[1] - 4 + 0.5 and f.get("place", [0, 0])[1] >= 4,
      f"a menu from a control near the window's foot opens above it (its foot a gap above the control's top), got top {f.get('place')} height {f.get('height')} for the control at {h}")
check(near([f.get("place", [0, 0])[0]], [h[0]]), f"and keeps its left edge on the control's, got {f.get('place')}")
allowed = ("GBM is not supported",)
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and not any(a in x for a in allowed)]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a menu asks the desktop to turn it over (a rectangle, anchor, gravity and adjustment on the pop-up), a rule with no words is a hair line, and the program's own placing turns a menu over where there is no room below")
PYEOF
