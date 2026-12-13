#!/usr/bin/env bash
# Check: the Chart panel as a builder. A chart Claude showed can be turned from bars into a line and back, its rows
# can be changed and added to in the table under it (a word where a number belongs is refused), each change draws
# the chart again, and the chart is saved as a picture file in the downloads folder without writing over one that
# is there. A stand-in MCP client shows the chart from inside the app's terminal; the downloads folder is the
# check's own. Shows no window and uses no Claude Code. Needs the release build and python3. Set KEEP=<folder> to
# keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
mkdir "$work/downloads" "$work/site"
sed "s|CLIENT|$here/chart_builder/client.py|g; s|OUT|$work|g" "$here/chart_builder/steps.json" > "$work/steps.json"
(cd "$work/site" && QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_DOWNLOADS="$work/downloads" ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PY'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
s = facts("start")
check((s.get("mark"), s.get("canSwitch"), s.get("edits")) == ("bar", True, 0), f"a bar chart opens as bars and can be switched, got {s.get('mark')!r} {s.get('canSwitch')} {s.get('edits')}")
l = facts("line")
check(l.get("mark") == "line", f"choosing Line draws the same rows as a line, got {l.get('mark')!r}")
check(len(l.get("marks") or []) >= 3, f"the line has a point for each row to point at, got {len(l.get('marks') or [])} marks")
e = facts("edited")
rows = json.loads(e.get("rowsNow") or "[]")
check(rows == [{"Week of": "Oct 26", "Commits": 61}, {"Week of": "Nov 2", "Commits": 50}, {"Week of": "Nov 9", "Commits": 17}, {"Week of": "Nov 16", "Commits": 9}],
      f"a changed number is kept as a number, a word where a number belongs is refused, and a row is added and filled in, got {rows}")
check((e.get("mark"), e.get("edits")) == ("bar", 4), f"back to bars, with four changes counted (the refused one is not), got {e.get('mark')!r} {e.get('edits')}")
check(facts("saved").get("savedAs") == "Commits per week.svg" and facts("saved-again").get("savedAs") == "Commits per week 2.svg",
      f"saving twice writes two files and writes over nothing, got {facts('saved').get('savedAs')!r} then {facts('saved-again').get('savedAs')!r}")
tb = facts("table")
trows = json.loads(tb.get("rowsNow") or "[]")
check(trows == [{"Week of": "Nov 2", "Changes": 50}, {"Week of": "Nov 9", "Changes": 17}, {"Week of": "Nov 23", "Changes": 12}, {"Week of": "Nov 30", "Changes": 0}, {"Week of": "Dec 7", "Changes": 1204}],
      f"a column is renamed (and not to another column's name), a row is taken out, and pasted rows fill the table from the cell on and add rows, a word where a number belongs left out, got {trows}")
check(str(tb.get("outcome", "")).startswith("ok:5:bar") and tb.get("edits") == 7, f"the chart still draws, from five rows, with three more changes counted (the refused name is not), got {tb.get('outcome')!r} edits {tb.get('edits')}")
col = facts("column")
crows = json.loads(col.get("rowsNow") or "[]")
check([r.get("Reviews") for r in crows] == [7, 0, 0, 0, 0] and all("Column 3" not in r for r in crows) and len(crows) == 5,
      f"a column is added as numbers, filled in and renamed, got {crows}")
check(str(col.get("outcome", "")).startswith("ok:5:bar") and len(col.get("marks") or []) == 10,
      f"the added column is drawn beside the first, a bar for each row and column, got {col.get('outcome')!r} with {len(col.get('marks') or [])} marks")
saved = sorted(p.name for p in (work / "downloads").iterdir())
check(saved == ["Commits per week 2.svg", "Commits per week.svg"], f"the files are in the downloads folder, got {saved}")
if saved:
    text = (work / "downloads" / "Commits per week.svg").read_text()
    check(text.startswith("<svg") and 'xmlns="http://www.w3.org/2000/svg"' in text and "Nov 16" in text and "<rect" in text, "the saved file is the chart as drawn, changes and all, on its own ground")
# Three lines are expected, all from Qt's browser: two as it starts, and one about the machine's own table of file
# kinds (mime.cache), which it reads when a cell of the table is first written in.
allowed = ("DevTools listening", "GBM is not supported", "mime.cache")
log = [l for l in (work / "app.log").read_text().splitlines() if l.strip() and not any(a in l for a in allowed)]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a chart turns from bars into a line and back, its rows are changed and added to with numbers kept as numbers, it is saved as a picture file without writing over another, and a column is renamed, a row taken out, rows pasted in, and a column added that is drawn beside the first")
PY
