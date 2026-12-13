#!/usr/bin/env bash
# Check: the keys the Browser page's menu names do what it says. A page in a file (and the page it links to) is
# shown; real key events go through the window, which is not shown. It fails unless F5 and Ctrl+R reload the page
# (the page itself reports how it was loaded: "reload"), also while the panel's address field has the keyboard, and
# Alt+Left and Alt+Right go back and forward in the page's history, with the page and with the address field having
# the keyboard. Nothing is fetched. Needs the release build and python3. PANEL_MODE=window runs it with the page in
# the window's own scene.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
page_run "$here/page_keys/steps.json" "file://$here/page_keys/a.html"
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def where(name): return str(facts(name).get("address", "")).rsplit("/", 1)[-1]
check(facts("start").get("title") == "A navigate:1", f"the page starts as a first load, got {facts('start').get('title')!r}")
check(facts("f5").get("title") == "A reload:2", f"F5 reloads the page, got {facts('f5').get('title')!r}")
check(facts("ctrl-r").get("title") == "A reload:3", f"Ctrl+R reloads the page, got {facts('ctrl-r').get('title')!r}")
fieldF5 = facts("field-f5")
check(fieldF5.get("title") == "A reload:4", f"F5 reloads the page while the address field has the keyboard, got {fieldF5.get('title')!r}")
check(where("at-b") == "b.html", f"a press on the page's link goes to the other page, got {where('at-b')!r}")
check(where("back") == "a.html", f"Alt+Left goes back, got {where('back')!r}")
check(where("forward") == "b.html", f"Alt+Right goes forward, got {where('forward')!r}")
check(where("field-back") == "a.html", f"Alt+Left goes back while the address field has the keyboard, got {where('field-back')!r}")
check(where("field-forward") == "b.html", f"Alt+Right goes forward while the address field has the keyboard, got {where('field-forward')!r}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: F5, Ctrl+R, Alt+Left and Alt+Right work on the Browser page and from its address field")
PYEOF
