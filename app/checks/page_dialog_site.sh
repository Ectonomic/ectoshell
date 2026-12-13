#!/usr/bin/env bash
# Check: a question the Browser page asks (alert, here) names the site that asks on its card: the host of the page
# whose script asked, as "127.0.0.1:<port> says", and the card of a page in a file says "This file says"
# (`page_dialogs.sh`). The page is served from this machine; the real pointer presses its button through the window,
# which is not shown. Needs the release build and python3. PANEL_MODE=window runs it with the page in the window's
# own scene.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
mkdir -p "$work/served"
cp "$here/page_dialogs/page.html" "$work/served/page.html"
serve "$work/served"
page_run "$here/page_dialog_site/steps.json" "http://127.0.0.1:$port/page.html"
python3 -I - "$work" "$port" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1]); port = sys.argv[2]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
try: asked = json.loads((work / "alert.json").read_text()).get("askFacts") or {}
except Exception as e: asked = {}; failures.append(f"nothing was written ({e})")
check(asked.get("heading") == f"127.0.0.1:{port} says", f"the card names the site that asks, got {asked.get('heading')!r}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a page's question names the site that asks")
PYEOF
