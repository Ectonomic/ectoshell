#!/usr/bin/env bash
# Check: characters that draw lines and blocks are whole from cell to cell and from row to row. A real shell prints
# three rows of them, and the window's own picture is measured (the window is not shown). It fails unless: an
# upright line on three rows has no gap between the rows; full blocks on three rows fill their cells with no seam;
# a level line across three cells has no gap between the cells; a square box, a round-cornered box and a double-line box are each
# closed, their sides reaching the corners, and an upright double line has no gap between the rows. Uses no Claude Code; the person's settings are not touched. Needs the
# release build and python3. Set KEEP=<folder> to keep the window's picture.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/box_chars/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= LC_ALL=C.UTF-8 ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 60 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
line = facts("line")
check(line.get("found") and line.get("rows") == line.get("height") and 1 <= line.get("columns", 0) <= 4, f"an upright line on three rows has no gap between the rows, got lit rows {line.get('rows')} of {line.get('height')}, {line.get('columns')} wide")
block = facts("block")
check(block.get("found") and block.get("lit", 0) >= 0.98 * block.get("width", 1) * block.get("height", 1), f"full blocks on three rows fill their cells with no seam, got {block.get('lit')} lit of {block.get('width', 0) * block.get('height', 0)}")
rule = facts("rule")
check(rule.get("found") and rule.get("columns") == rule.get("width") and 1 <= rule.get("rows", 0) <= 4, f"a level line across three cells has no gap between the cells, got lit columns {rule.get('columns')} of {rule.get('width')}, {rule.get('rows')} tall")
for name, words in (("corner", "a square box"), ("round", "a round-cornered box")):
    box = facts(name)
    # Its sides reach from one corner's stroke to the other's: all but half a cell at each end, across and down.
    check(box.get("found") and box.get("columns", 0) >= box.get("width", 1e9) * 2 / 3 - 2 and box.get("rows", 0) >= box.get("height", 1e9) * (0.5 if name == "corner" else 0.66) - 2,
          f"{words} is closed, its sides reaching its corners, got lit columns {box.get('columns')} of {box.get('width')} and lit rows {box.get('rows')} of {box.get('height')}")
twin = facts("double_line")
check(twin.get("found") and twin.get("rows") == twin.get("height") and 2 <= twin.get("columns", 0) <= 8, f"an upright double line on three rows has no gap between the rows, got lit rows {twin.get('rows')} of {twin.get('height')}, {twin.get('columns')} wide")
box = facts("double")
check(box.get("found") and box.get("columns", 0) >= box.get("width", 1e9) * 2 / 3 - 2 and box.get("rows", 0) >= box.get("height", 1e9) * 0.66 - 2,
      f"a double-line box is closed, its sides reaching its corners, got lit columns {box.get('columns')} of {box.get('width')} and lit rows {box.get('rows')} of {box.get('height')}")
log = [x for x in (work / "run.log").read_text().splitlines() if x.strip()]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: lines and blocks are whole from cell to cell and row to row: an upright line, full blocks, a level line, a square box, a round-cornered box and a double-line box")
PYEOF
