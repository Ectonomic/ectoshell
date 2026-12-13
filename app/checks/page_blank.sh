#!/usr/bin/env bash
# Check: a Browser panel with no page yet (opened from the plus) has nothing to reload. The toolbar's reload button
# cannot be pressed (nor back or forward), and the page's own menu offers Reload switched off. Real pointer events
# go through the window, which is not shown; nothing is fetched. Needs the release build and python3.
# PANEL_MODE=window runs it with the page in the window's own scene.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
page_run "$here/page_blank/steps.json" ""
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
buttons = facts("buttons")
check(buttons.get("reload", {}).get("enabled") is False, f"on a Browser with no page the reload button cannot be pressed, got {buttons.get('reload')}")
check(buttons.get("back", {}).get("enabled") is False and buttons.get("forward", {}).get("enabled") is False, f"nor back and forward, got {buttons.get('back')} {buttons.get('forward')}")
menu = {i.get("key"): i.get("off") for i in facts("menu").get("items") or []}
check(menu.get("reload") is True, f"the page's menu offers Reload switched off, got {menu}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a Browser with no page has no reload to press")
PYEOF
