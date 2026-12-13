#!/usr/bin/env bash
# Check: the Chart panel's table behaves as a table. A Chart panel is added from the plus (a table of one empty row,
# a Name and a Value) in a window that is never shown, and the table is pressed and typed in with real pointer and key
# events through the window. It fails unless: a cell that takes the keyboard has all it holds selected (the Value's 0, so
# typing 12 gives 12 and not 120); Tab goes to the next cell with what was typed kept, and a second Tab down to the next
# row's; "Add a row" gives the new row's first cell the keyboard; Shift Tab goes back; Enter keeps what was typed and
# goes to the cell below; nothing typed is lost, even typed straight after a Tab; and the chart is drawn again from
# the rows as each is kept; and the button that opens the chart in another program says in the foot when the desktop
# refuses (a check's desktop is made to). Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
python3 -I "$here/chart_table/steps.py" "$work"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def where(name):
    f = facts(name)
    w = json.loads(f.get("whereNow") or "{}")
    cells, at = w.get("cells", []), w.get("active", -1)
    cell = cells[at] if 0 <= at < len(cells) else None
    return f, w, cell, (cell["row"], cell["column"]) if cell else None
def rows(name):
    return json.loads(facts(name).get("rowsNow") or "[]")
f, w, cell, place = where("start")
check(str(f.get("outcome", "")).startswith("ok:1:bar") and len(w.get("cells", [])) == 4, f"the table starts as a heading and a row of a Name and a Value, got {f.get('outcome')!r} and {len(w.get('cells', []))} cells")
f, w, cell, place = where("name-pressed")
check(place == (0, "Name"), f"a press on a cell gives it the keyboard, got {place}")
f, w, cell, place = where("name-typed")
check(place == (0, "Name") and cell["text"] == "Apples", f"letters typed go into the cell, got {place} holding {cell and cell['text']!r}")
f, w, cell, place = where("after-tab")
check(place == (0, "Value"), f"Tab goes to the next cell, got {place}")
check(w.get("selected") == "0" and cell["text"] == "0", f"the cell that takes the keyboard has all it holds selected, got selected {w.get('selected')!r} in {cell and cell['text']!r}")
check(rows("after-tab") == [{"Name": "Apples", "Value": 0}], f"what was typed before Tab is kept, got {rows('after-tab')}")
f, w, cell, place = where("value-typed")
check(place == (0, "Value") and cell["text"] == "12", f"typing 12 into the Value gives 12 and not 120, got {place} holding {cell and cell['text']!r}")
f, w, cell, place = where("tab-out")
check(rows("tab-out") == [{"Name": "Apples", "Value": 12}], f"the number is kept when the cell is left, got {rows('tab-out')}")
f, w, cell, place = where("row-added")
check(place == (1, "Name"), f"Add a row gives the new row's first cell the keyboard, got {place}")
check(len(rows("row-added")) == 2, f"and adds the row, got {rows('row-added')}")
check(rows("row-two") == [{"Name": "Apples", "Value": 12}, {"Name": "Pears", "Value": 7}], f"typing straight into the new row, across with Tab and kept with Enter, loses nothing, got {rows('row-two')}")
f, w, cell, place = where("shift-tab")
check(place == (1, "Name") and w.get("selected") == "Pears", f"Shift Tab goes back one cell, all selected, got {place} selected {w.get('selected')!r}")
f, w, cell, place = where("value-pressed")
check(place == (0, "Value") and w.get("selected") == "12", f"a press on a cell selects all it holds, got {place} selected {w.get('selected')!r}")
f, w, cell, place = where("enter-down")
check(place == (1, "Value"), f"Enter goes to the cell below, got {place}")
check(rows("enter-down") == [{"Name": "Apples", "Value": 30}, {"Name": "Pears", "Value": 7}], f"and keeps what was typed, got {rows('enter-down')}")
m = facts("marks")
check(str(m.get("outcome", "")).startswith("ok:2:bar") and len(m.get("marks") or []) == 2, f"the chart is drawn again from the rows as they stand, a bar for each, got {m.get('outcome')!r} with {len(m.get('marks') or [])} marks")
check(m.get("edits") == 6, f"six changes were counted (two names, two numbers, a row and a number), got {m.get('edits')}")
check("The desktop did not open this chart in a program." in facts("open-refused").get("news", ""), f"an open the desktop refuses is told in the foot, got {facts('open-refused').get('news')!r}")
check("did not open" not in facts("open-taken").get("news", ""), f"and the words go when the desktop takes it, got {facts('open-taken').get('news')!r}")
# (Qt's browser prints three lines: two as it starts, and one about the machine's table of file kinds.)
allowed = ("DevTools listening", "GBM is not supported", "mime.cache")
log = [x for x in (work / "run.log").read_text().splitlines() if x.strip() and not any(a in x for a in allowed)]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the Chart panel's table takes Tab, Shift Tab and Enter across and down its cells, selects all a cell holds, gives a new row the keyboard, loses nothing typed, and draws the chart again as values are kept")
PYEOF
