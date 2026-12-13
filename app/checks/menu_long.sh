#!/usr/bin/env bash
# Check: a menu serves a long list. A menu of 200 rows (a heading before each twenty, every thirteenth row switched
# off, 400 pixels wide at the least, the keys starting on a row far down) is opened through the test driver and given
# real key, wheel and pointer events as its pop-up's own window gets them. It fails unless: the menu is no taller than
# 60 percent of the screen's room and as tall as that (so it scrolls), at least as wide as asked, with every row and
# heading listed and the switched-off rows off; it opens with the keys on the row asked for, in view; Down, End, Home,
# Page Down and Page Up move over the rows that can be chosen (never a heading or a switched-off row) and keep that
# row in view (Home shows the heading over the first row too); typing letters moves to the next row whose name starts
# with them, the same letter again goes on to the next, a letter that matches nothing leaves the row, and what was
# typed is forgotten after a moment; the wheel scrolls the rows and a press on a row after that chooses the row under
# the pointer; Enter and Space do nothing on a row switched off and choose on another; Escape closes it and
# tells its asker. Needs the release build and python3. The pop-up's window is never shown.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/menu_long/steps.json" > "$work/steps.json"
mkdir -p "$work/home"
(cd "$work" && HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" \
   QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def row(m):
    items = m.get("items", []); at = m.get("at", -1)
    return items[at] if 0 <= at < len(items) else {}
def name(m): return row(m).get("name", row(m).get("heading", ""))
o = facts("open")
items = o.get("items", [])
check(len(items) == 210 and sum(1 for i in items if "heading" in i) == 10, f"every row and heading is listed, got {len(items)} rows with {sum(1 for i in items if 'heading' in i)} headings")
check([i.get("key") for i in items if i.get("off")] == ["o12", "o25", "o38", "o51", "o64", "o77", "o90", "o103", "o116", "o129", "o142", "o155", "o168", "o181", "o194"], "the rows switched off are off and no others")
cap = o.get("cap", 0); room = o.get("screenHeight", 0)
check(room > 0 and cap == int(room * 0.6), f"the tallest it may be is 60 percent of the screen's room, got {cap} of {room}")
check(o.get("height") == cap and o.get("scrolls") is True, f"a list longer than that is as tall as the cap and scrolls, got {o.get('height')} of {cap}")
check(o.get("width", 0) >= 400, f"it is at least as wide as asked, got {o.get('width')}")
check(o.get("at") == 100 and name(o) == "Elder 95" and o.get("atShows") is True and o.get("scroll", 0) > 0, f"it opens with the keys on the row asked for, in view, got at {o.get('at')} {name(o)!r} in view {o.get('atShows')} scroll {o.get('scroll')}")
check(o.get("keyboardIn") is True, "the pop-up has the keyboard")
d = facts("down")
check(d.get("at") == 101 and d.get("atShows") is True, f"Down goes to the next row, got {d.get('at')}")
e = facts("end")
check(name(e) == "Damson 199" and e.get("atShows") is True, f"End goes to the last row, in view, got {name(e)!r} in view {e.get('atShows')}")
check(e.get("scroll") == e.get("content", 0) - e.get("view", 0), f"and the list is scrolled to its foot, got {e.get('scroll')} of {e.get('content')} less {e.get('view')}")
h = facts("home")
check(name(h) == "Apple 0" and h.get("scroll") == 0, f"Home goes to the first row that can be chosen (not the heading over it) and shows the heading, got {name(h)!r} scroll {h.get('scroll')}")
pd = facts("pagedown")
check(pd.get("at", 0) > 20 and pd.get("atShows") is True and not row(pd).get("off") and "heading" not in row(pd), f"Page Down goes a page on, to a row that can be chosen, in view, got {pd.get('at')} {name(pd)!r}")
pu = facts("pageup")
check(pu.get("at", 99) < pd.get("at", 0) and pu.get("atShows") is True, f"Page Up goes back, in view, got {pu.get('at')} after {pd.get('at')}")
tf = facts("type-f")
check(name(tf).startswith("Fig") and tf.get("typed") == "f" and tf.get("atShows") is True, f"typing f goes to the next row starting with f, got {name(tf)!r}")
tff = facts("type-ff")
check(name(tff).startswith("Fig") and tff.get("at", 0) > tf.get("at", 0) and "Fig 12" != name(tff), f"the same letter again goes on to the next, skipping a row switched off, got {name(tff)!r} after {name(tf)!r}")
check(facts("type-forgot").get("typed") == "", "what was typed is forgotten after a moment")
tg = facts("type-gra")
check(name(tg).startswith("Grape") and tg.get("typed") == "gra" and tg.get("atShows") is True, f"typing gra goes to a row starting with gra, got {name(tg)!r}")
tz = facts("type-z")
check(name(tz) == name(tg), f"a letter no row starts with leaves the row where it was, got {name(tz)!r}")
wd = facts("wheel-down"); wu = facts("wheel-up")
check(wd.get("scroll", 0) > 100 and wu.get("scroll", 1) == 0, f"the wheel scrolls the rows and back, got {wd.get('scroll')} then {wu.get('scroll')}")
check(facts("escaped").get("open") is False, "Escape closes the menu")
check(facts("after-press").get("open") is False, "a press on a row closes the menu")
off = facts("off-enter")
check(off.get("open") is True and row(off).get("off") is True and off.get("at") == 13, f"Enter on a row switched off does nothing, got open {off.get('open')} at {off.get('at')}")
sp = facts("space")
check(sp.get("open") is False, "Space chooses the row the keys are on")
check(facts("probe") == ["long:closed", "long:chosen:o14", "long:closed", "long:chosen:o13", "long:closed"],
      f"Escape tells the asker it closed, a press chose the row under the pointer after the wheel moved the rows (row 15 is o14), Space chose o13, got {facts('probe')}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a menu of 200 rows is no taller than 60 percent of the screen, scrolls by the wheel and the keys keeping the row in view, finds a row by its first letters, and chooses by press and by key")
PYEOF
