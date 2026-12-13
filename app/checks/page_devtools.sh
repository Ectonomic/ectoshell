#!/usr/bin/env bash
# Check: the web inspector, for a Browser page. A page served from this machine is inspected with F12 and Ctrl+Shift+I (the real
# keys through the window) and with "Inspect" in the page's menu on an element; the window is not shown. It fails unless: the
# inspector is a window of its own wearing the app's own frame and bar (frameless, "Inspector" and the page's title, a close
# button) that holds the browser's inspector for that page (the inspector's view loads a `devtools://` address and is bound to
# the page's view); the keys open one and a second press opens no second; the bar's close button closes it (a real press) and
# the keys open it again; "Inspect" in the menu opens it and the browser is asked to inspect the pressed element once; a
# second tab has an inspector of its own, which goes when that tab is closed (the first one stays), and the page's goes when the
# page's tab is closed; and a Browser with no page offers Inspect switched off and opens nothing. Which element the inspector
# then selects is not read back. Needs the release build and python3. PANEL_MODE=window runs it with the page
# in the window's own scene.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
mkdir -p "$work/served"
cp "$here/page_devtools/served/page.html" "$work/served/page.html"
printf '<!doctype html>\n<title>The other page</title>\n<p>Other.</p>\n' > "$work/served/other.html"
serve "$work/served"
page_run "$here/page_devtools/steps.json" "http://127.0.0.1:$port/page.html"
cp "$work/app.log" "$work/app-page.log"
page_run "$here/page_devtools/blank.json" ""
cp "$work/app.log" "$work/app-blank.log"
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
check(facts("d0-none") == {}, f"no inspector is open to begin with, got {list(facts('d0-none'))}")
d1 = facts("d1-f12")
check(list(d1) == ["browser"], f"F12 opens an inspector for the page, got {list(d1)}")
w = d1.get("browser", {})
dress = w.get("dress", {})
check(dress.get("frameless") is True and (dress.get("bar") or {}).get("title", "").startswith("Inspector") and (dress.get("bar") or {}).get("buttons") == ["close"],
      f"it is a window in the app's own frame and bar, with the page's title and a close button, got {dress.get('frameless')} {(dress.get('bar') or {}).get('title')!r} {(dress.get('bar') or {}).get('buttons')}")
check("Inspect me" in w.get("title", "") and (dress.get("bar") or {}).get("title") == w.get("title"), f"named for the page it inspects, got {w.get('title')!r}")
check(w.get("inspects") is True and w.get("open") is True and w.get("kept") is True, f"it holds the inspector for the page, got {w}")
check(str(w.get("url", "")).startswith("devtools://"), f"its view loads the browser's inspector, got {w.get('url')!r}")
check(list(facts("d2-again")) == ["browser"], f"Ctrl+Shift+I with it open opens no second, got {list(facts('d2-again'))}")
check(facts("d3-closed") == {}, f"the bar's close button (a real press) closes it, got {list(facts('d3-closed'))}")
d4 = facts("d4-reopened")
check(list(d4) == ["browser"] and d4["browser"].get("inspects") is True and str(d4["browser"].get("url", "")).startswith("devtools://"), f"Ctrl+Shift+I opens it again, got {list(d4)}")
menu = {i.get("key"): i for i in facts("menu").get("items") or []}
check(menu.get("inspect", {}).get("name") == "Inspect" and menu.get("inspect", {}).get("keys") == "F12" and not menu.get("inspect", {}).get("off"), f"the page's menu offers Inspect with its key, got {menu.get('inspect')}")
t1 = facts("t1-inspect")
check(((t1.get("primary") or {}).get("page") or {}).get("inspected") == 1, f"Inspect asks the browser to inspect the pressed element once, got {((t1.get('primary') or {}).get('page') or {}).get('inspected')}")
d6 = facts("d6-two")
for key, win in d6.items():
    check(win.get("state") in ("loaded", "missing") and win.get("note") is (win.get("state") == "missing"),
          f"the inspector for {key} shows the browser's inspector, or says in plain words that it is not installed, got state {win.get('state')!r} note {win.get('note')!r}")
check(len(d6) > 0, "an inspector is open to be read five seconds after it was asked for")
d5 = facts("d5-inspect")
check(list(d5) == ["browser"] and d5["browser"].get("inspects") is True, f"and the inspector is open for the page, got {list(d5)}")
d6 = facts("d6-two")
check(sorted(d6) == ["browser", "browser:1"] and d6.get("browser:1", {}).get("inspects") is True and "The other page" in d6.get("browser:1", {}).get("title", ""), f"a second tab has an inspector of its own, got {sorted(d6)}")
check(sorted(facts("d7-tab-closed")) == ["browser"], f"it goes when its tab is closed and the page's stays, got {sorted(facts('d7-tab-closed'))}")
check(facts("d8-page-closed") == {}, f"the page's goes when the page's tab is closed, got {list(facts('d8-page-closed'))}")
blank = {i.get("key"): i.get("off") for i in facts("blank-menu").get("items") or []}
check(blank.get("inspect") is True, f"a Browser with no page offers Inspect switched off, got {blank}")
check(facts("blank") == {}, f"and F12 there opens nothing, got {list(facts('blank'))}")
for log_name in ("app-page.log", "app-blank.log"):
    log = [x for x in (work / log_name).read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")
           and "Fontconfig error: Cannot load default config file" not in x
           and "rejected by interface blink.mojom.Widget" not in x]  # the inspector's own process, and the engine now and then as a view is made
    check(not log, f"the app printed messages ({log_name}): " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: F12, Ctrl+Shift+I and the page's menu open the web inspector in a window of the app's own frame, and it goes with its page's tab")
PYEOF
