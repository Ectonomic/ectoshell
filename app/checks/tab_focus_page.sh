#!/usr/bin/env bash
# Check: Tab and the Browser page. A page in a file with two links and a button is shown in the window's own scene (a
# window that is not shown), and real key events go through the real window. It fails unless Tab goes through the panel's
# own controls in the order they stand (the tab strip, then reload, the address field, the button that opens the page
# in the person's browser), each wearing its ring but the address field, which has a cursor of its own, and then into
# the page, where Tab is the page's own (it goes from one link to the next, and the window's keyboard stays on the page),
# every press area of the panel is inside a control Tab reaches, and F6 goes from the page to the address field (as in
# Chrome and Firefox) and from there to the next region of the window (the title bar), whose first control wears its
# ring. The page is never fetched from anywhere: it is a file.
# `tab_focus.sh` does the rest of the window. Needs the release build and python3.
set -euo pipefail
export PANEL_MODE=window
source "$(dirname "$0")/page_run.inc"
page_run "$here/tab_focus/page.json" "file://$here/tab_focus/a.html"
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
w = facts("p-walk")
seen = [s for s in w.get("seen", []) if s]
check(facts("p-state0").get("panel") == "browser" and facts("p-state0").get("region") == "titlebar", f"the walk begins in the title bar with the Browser panel showing, got {facts('p-state0')}")
column = [s for s in seen if s["region"] == "column"]
names = [s["label"] for s in column]
check("Add a panel" in names and "Reload" in names and "Open in your browser" in names, f"Tab reaches the tab strip's plus and the Browser panel's own buttons, got {names}")
tools = column[names.index("Add a panel") + 1:] if "Add a panel" in names else []
xs = [s["box"][0] for s in tools[:-1]]
check(len(tools) >= 4 and xs == sorted(xs), f"after the tab strip Tab goes along the toolbar left to right and then into the page, got {[(s['label'][:20], s['box'][0]) for s in tools]}")
check(all(s["ring"] for s in seen if s["type"] != "QQuickTextInput" and "RenderWidget" not in s["type"]), f"each control the keyboard comes to wears its ring, got {[s['label'] for s in seen if not s['ring']]}")
check(w.get("stuck") is True and "RenderWidget" in seen[-1]["type"], f"Tab goes into the page and stays there, got stuck {w.get('stuck')} at {seen[-1]['type'] if seen else None}")
loose = [f"{c['type'][:30]} in {c['parent'][:24]} ({c['label'][:24]!r}) at {c['box']}" for c in w.get("clickables", []) if c["tabbable"] is None]
check(not loose, f"every press area of the panel is inside a control Tab reaches: {loose[:5]}")
ids = {s["id"] for s in seen}
unreached = [f"{c['label'][:24]!r}" for c in w.get("clickables", []) if c["tabbable"] is not None and c["tabbable"] not in ids]
check(not unreached, f"every control Tab should reach was reached: {unreached[:5]}")
check(facts("p-title0").get("title") == "Tab one" and facts("p-title1").get("title") == "Tab two" and facts("p-title").get("title") == "Tab three", f"in the page Tab is the page's own: it goes from one link to the next, got {facts('p-title0').get('title')!r}, {facts('p-title1').get('title')!r}, {facts('p-title').get('title')!r}")
pt = facts("p-page-tab")
check("RenderWidget" in pt.get("at", {}).get("type", "") and facts("p-state1").get("region") == "column", f"and the window's keyboard stays on the page, got {pt.get('at', {}).get('type')} in {facts('p-state1').get('region')}")
field = facts("p-field").get("addressFacts") or {}
check(facts("p-address").get("at", {}).get("type") == "QQuickTextInput" and field.get("keys") is True and field.get("chosen") == field.get("text") != "",
      f"F6 in the page goes to the address field with the whole address chosen, as in Chrome and Firefox, got {facts('p-address').get('at', {}).get('type')} {field}")
check(facts("p-state2").get("region") == "titlebar", f"F6 in the address field leaves the Browser panel for the next region, got {facts('p-state2').get('region')}")
left = facts("p-left")
check(left.get("at", {}).get("region") == "titlebar" and left["at"]["ring"] is True, f"and its first control wears its ring, got {left.get('at')}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ") and "mime_util_xdg" not in x]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: Tab goes through the Browser panel's controls and into the page, where it is the page's own, and F6 goes to the address field and then leaves the panel")
PYEOF
