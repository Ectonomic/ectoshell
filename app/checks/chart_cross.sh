#!/usr/bin/env bash
# Check: what is typed in a cell of the Chart panel's table stays in view next to the mark that takes the row out. A Chart
# panel is added from the plus in a window that is never shown, a second row is added, and the pointer rests in that
# row's Value (the mark shows under the pointer) while two digits and then six are typed with real key events through
# the window. It fails unless the mark is shown, its box and the cell's box do not overlap, the typed words end before
# the mark begins, the cell holds all of them, and they are what was typed. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
python3 -I "$here/chart_cross/steps.py" "$work"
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
for name, digits in (("two", "25"), ("six", "253456")):
    w = json.loads(facts(name).get("whereNow") or "{}")
    cell = next((c for c in w.get("cells", []) if (c["row"], c["column"]) == (1, "Value")), None)
    cross = next((r for r in w.get("removes", []) if r["row"] == 1), None)
    check(cell is not None and cross is not None, f"{name}: the second row's Value and its mark are on the page, got {cell} and {cross}")
    if cell is None or cross is None: continue
    check(cross["shown"], f"{name}: the mark that takes the row out shows under the pointer, got {cross}")
    cell_right, cross_left = cell["rect"][0] + cell["rect"][2], cross["rect"][0]
    check(cell_right <= cross_left, f"{name}: the cell (right edge {cell_right}) and the mark (left edge {cross_left}) do not overlap")
    check(cell["textRight"] <= cross_left, f"{name}: the words end at {cell['textRight']} and the mark begins at {cross_left}")
    check(cell["fits"], f"{name}: the cell holds all of what was typed")
    check(cell["text"] == digits and w.get("typed") == digits, f"{name}: what was typed is in the cell, got {cell['text']!r}")
log = [x for x in (work / "run.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and "mime.cache" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: what is typed in a cell stays clear of the mark that takes the row out, at two digits and at six")
PYEOF
