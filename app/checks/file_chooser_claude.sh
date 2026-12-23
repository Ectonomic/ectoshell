#!/usr/bin/env bash
# Check: a page's file button stays the person's while Claude's browser tools are connected. A stand-in connects the real,
# unmodified Playwright MCP server (which asks the browser for every page's file choosers and never gives them back) and
# chooses a tab with a file button. It fails unless a press of the person's opens Ectoshell's own file chooser, a press of
# Claude's (`browser_click`) opens none and lets Claude give the page a file (`browser_file_upload`), and the person's next
# press opens the file chooser again. Shows no window and uses no Claude Code. Needs the release build, python3 and `playwright-mcp` on PATH.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
mkdir -p "$work/served"; cp "$here"/file_chooser_claude/*.html "$work/served/"
serve "$work/served"
# (Playwright's sockets need a short folder name; see browser_drive.sh.)
sockets="${XDG_RUNTIME_DIR:-$work}/ecto-pw-file"; mkdir -p "$sockets"
trap 'cleanup; rm -rf "$sockets"' EXIT
sed "s|DRIVE\"|$here/file_chooser_claude/drive.py\"|" "$here/file_chooser_claude/steps.json" > "$work/file-steps.json"
page_env="PWTEST_SOCKETS_DIR=$sockets" PAGE_TIMEOUT=120 page_run "$work/file-steps.json" "http://127.0.0.1:$port/opener.html"
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def is_open(name):
    try: return json.loads((work / f"{name}.json").read_text()).get("open")
    except Exception as e: failures.append(f"{name}: nothing was written ({e})")
lines = (work / "drive.txt").read_text().splitlines() if (work / "drive.txt").exists() else []
if "DRIVE no-server" in lines: sys.exit("FAILED: the Playwright MCP server is not installed (no playwright-mcp on PATH), so nothing was driven")
check("DRIVE over" in lines, "the drive must come to its end")
check(is_open("person") is True, "the person's press opens the file chooser while Claude's tools are connected")
check(is_open("canceled") is False, "(the file chooser closes again)")
check(is_open("claude") is False and "CHOOSER Claude's" in lines, "Claude's press opens no file chooser in the window, and Claude is told of one")
check("TITLE Chosen claude.txt" in lines, f"and Claude gives the page a file, got {[l for l in lines if l.startswith('TITLE')]}")
check(is_open("again") is True, "and the person's next press opens the file chooser")
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: with Claude's browser tools connected the person's press on a page's file button opens the file chooser, and Claude's press lets Claude give the page a file")
PYEOF
