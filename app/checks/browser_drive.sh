#!/usr/bin/env bash
# Check: the real Playwright MCP server drives the page in the Browser panel. Inside the app's own terminal a
# stand-in (checks/browser_drive/drive.py) starts the server exactly as the terminal's MCP file says to, reads
# the page, presses a button on it by the reference Playwright gave, and takes a screenshot; the page's own
# count must go up. The app also shows a chart, whose page shares the browser; the server's list of tabs must hold
# the one tab open in the Browser and no other page (several tabs: browser_tabs.sh). Shows no window and uses no Claude Code. Needs the release build, python3 and the
# Playwright MCP server (`playwright-mcp` on PATH); without it the check says so and fails.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
# Playwright puts its sockets in a folder named by PWTEST_SOCKETS_DIR; a long temporary folder name overruns the
# limit on a socket's path, so the run gets a short one of its own, removed afterwards.
sockets="${XDG_RUNTIME_DIR:-$work}/ecto-pw-relay"
mkdir -p "$sockets"
trap '[ -n "${KEEP:-}" ] && cp -r "$work"/run* "$KEEP"/ 2>/dev/null; rm -rf "$work" "$sockets"' EXIT
cat > "$work/page.html" <<'HTML'
<!doctype html><meta charset="utf-8"><title>Drive check</title>
<h1>Drive check</h1>
<button id="b" onclick="n=(window.n||0)+1;document.getElementById('o').textContent='pressed '+n">Count me</button>
<p id="o">pressed 0</p>
HTML
# Two runs: the page open in the panel before Playwright is used, and (ECTO_DRIVE_LATE) Playwright used first, with
# the panel's page opened only after, by Ectoshell's own browser_open.
for late in "" yes; do
out=$work/run${late:+-late}; mkdir -p "$out"; cp "$work/page.html" "$out/"
sed "s|@DRIVE@|$here/browser_drive/drive.py|g; s|@OUT@|$out|g" "$here/browser_drive/steps.json" > "$out/steps.json"
if [ -n "$late" ]; then
  (cd "$out" && QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 PWTEST_SOCKETS_DIR="$sockets" ECTO_DRIVE_LATE="file://$out/page.html" ECTO_SCRIPT="$out/steps.json" timeout 100 "$app" > "$out/app.log" 2>&1) || true
else
  (cd "$out" && QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 PWTEST_SOCKETS_DIR="$sockets" ECTO_BROWSER="file://$out/page.html" ECTO_SCRIPT="$out/steps.json" timeout 100 "$app" > "$out/app.log" 2>&1) || true
fi
python3 -I - "$out" "$late" <<'PY'
import sys, pathlib
work = pathlib.Path(sys.argv[1])
late = bool(sys.argv[2])
lines = (work / "drive.txt").read_text().splitlines() if (work / "drive.txt").exists() else []
said = lambda start: next((l for l in lines if l.startswith(start)), "")
failures = []
def check(ok, what):
    if not ok: failures.append(what)
check("DRIVE no-server" not in lines, "the Playwright MCP server is not installed (no playwright-mcp on PATH), so nothing was driven")
check(said("TOOLS") and int(said("TOOLS").split()[1]) > 5, "the Playwright MCP server must start and list its tools")
check(said("CHART") == "CHART done", "the app must be showing a chart before Playwright looks: " + said("CHART"))
# Claude's pointer: the press Playwright made is shown on the page, and the panel's foot says what was pressed.
import json
try: claude = json.loads((work / "page.json").read_text()).get("claude") or {}
except Exception as e: claude = {"error": str(e)}
at = claude.get("at") or {}
check(claude.get("on") == "Count me" and 0 < at.get("x", 0) < 400 and 0 < at.get("y", 0) < 300, f"Claude's pointer is where its tools pressed, on the button, and names it, got {claude}")
check("<b>Claude</b>" in claude.get("foot", "") and "Count me" in claude.get("foot", "") and "\u00d7" in claude.get("size", ""), f"the panel's foot says what Claude pressed, and the page's size, got {claude.get('foot')!r} {claude.get('size')!r}")
tab_rows = [l for l in lines if l.startswith("TAB ")]
check(said("TABS") == "TABS 1", "with one Browser tab open Playwright must list that tab and no other page, got: " + said("TABS") + " " + " | ".join(tab_rows))
check(len(tab_rows) == 1 and "Drive check" in tab_rows[0], "the one tab must be the Browser panel's page (Drive check), got: " + " | ".join(tab_rows))
check(not any("/chart/" in l or "[chart:" in l for l in tab_rows), "the chart's page must not be among the tabs: " + " | ".join(tab_rows))
check(said("CALL browser_snapshot") == "CALL browser_snapshot done", "reading the page must work: " + said("CALL browser_snapshot"))
check(said("BUTTON") not in ("", "BUTTON not-found"), "the page's button must be in what Playwright read")
check(said("CALL browser_click") == "CALL browser_click done", "pressing the button must work: " + said("CALL browser_click"))
check(said("AFTER") == "AFTER pressed 1", "the page's own count must go up by one press: " + said("AFTER"))
check(said("SHOT").startswith("SHOT done") and "image" in said("SHOT"), "a screenshot must come back as a picture: " + said("SHOT"))
if late: check(said("OPENED") == "OPENED done", "Ectoshell's browser_open must open the page after Playwright was used: " + said("OPENED"))
if failures:
    print(("FAILED (Playwright used before the panel had a page)" if late else "FAILED") + "\n - " + "\n - ".join(failures))
    print("\n".join(lines[:12])); sys.exit(1)
if late: print("ok: Playwright used before the panel had a page reaches the page opened after it: it reads it, presses its button once and takes a screenshot"); sys.exit(0)
print("ok: the Playwright MCP server sees the panel's page and no other tab (a chart is showing), reads it, presses its button once (the page counted 1) and takes a screenshot")
PY
done
