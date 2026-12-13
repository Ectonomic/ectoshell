#!/usr/bin/env bash
# Check: "Open in your browser" on the Browser panel's toolbar hands the page's own address to the person's browser,
# whether the page is a web page or a file (a file's address went to the desktop's usual way before, which opened
# the HTML in whatever program edits it). A page in a file is shown, the toolbar's button is pressed with the real
# pointer, and what the shell hands outward is read (a check opens nothing on the desktop). The rule itself, which
# kinds of address a browser's new window is asked for, is held by `app/crates/ecto-machine/tests/browser.rs`.
# Needs the release build and python3. PANEL_MODE=window runs it with the page in the window's own scene.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
page_run "$here/page_outside/steps.json" "file://$here/page_outside/page.html"
python3 -I - "$work" "$here/page_outside/page.html" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1]); page = sys.argv[2]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
try: out = json.loads((work / "outside.json").read_text())
except Exception as e: out = {}; failures.append(f"nothing was written ({e})")
check(out.get("openedOutside") == "file://" + page, f"the button hands the page's own address outward, got {out.get('openedOutside')!r}")
check(out.get("openedAsPage") is True, f"the address goes as the Browser panel's own page (so a file goes to the browser), got {out.get('openedAsPage')!r}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: Open in your browser hands a file page's address to the browser as the panel's own page")
PYEOF
