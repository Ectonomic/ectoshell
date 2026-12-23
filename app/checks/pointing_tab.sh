#!/usr/bin/env bash
# Check: the pointer button works in every Browser tab, not only in the first. A page opens two tabs from its links, one
# before a stand-in named "claude" runs in the app's terminal and one while it does. In each tab the toolbar's pointer button is
# pressed with the real pointer, a button on the page is pressed, and a note is written. It fails unless the button is switched
# off in a tab while no Claude Code runs, switches pointing on in each tab once one does, the press stays off the page and marks
# the button, and each note reaches Claude Code as one message that names the tab's own address. Shows no window and
# uses no Claude Code. Needs the release build and python3.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
mkdir -p "$work/served"
cp "$here/pointing/page.html" "$work/served/"
cp "$here/pointing_tab/opener.html" "$work/served/"
serve "$work/served"
trap 'for pid in $(pgrep -u "$(id -u)" -f "$here/pointing/claude $work" || true); do kill "$pid" 2>/dev/null || true; done; cleanup' EXIT
sed "s|STANDIN|$here/pointing/claude|" "$here/pointing_tab/steps.json" > "$work/tab-steps.json"
page_run "$work/tab-steps.json" "http://127.0.0.1:$port/opener.html"
python3 -I - "$work" "http://127.0.0.1:$port" <<'PYEOF'
import json, sys, pathlib
work, site = pathlib.Path(sys.argv[1]), sys.argv[2]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text()) or {}
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
check(facts("before").get("pointer", {}).get("enabled") is False, "with no Claude Code in the shell a tab's pointer button is switched off")
for name in ("first", "second"):
    buttons, p = facts(f"{name}-buttons"), facts(name)
    check(buttons.get("pointer", {}).get("enabled") is True, f"{name} tab: the pointer button can be pressed while Claude Code runs")
    check(p.get("tab") is True and p.get("pointing") is True, f"{name} tab: the press on it switches pointing on, got {p.get('pointing')} (a tab: {p.get('tab')})")
    at = p.get("pointed") or {}
    check((at.get("kind"), at.get("text")) == ("button", "Play the reel 15 s") and p.get("title") == "presses 0", f"{name} tab: a press marks the button and stays off the page, got {at} {p.get('title')!r}")
heard = (work / "heard.txt").read_text().splitlines() if (work / "heard.txt").exists() else []
want = [f'I pointed at the button "Play the reel 15 s" in the Browser panel (page {site}/page.html?{n}, selector button.btn.reel-play). {note}' for n, note in (("one", "From the first tab."), ("two", "From the second tab."))]
check(heard == want, f"each note reaches Claude Code as one message with the tab's own address, got {heard}")
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the pointer button works in a Browser tab opened before Claude Code and in one opened while Claude Code runs, and each note names the tab's own page")
PYEOF
