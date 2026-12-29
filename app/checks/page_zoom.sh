#!/usr/bin/env bash
# Check: the Browser page's zoom. Ctrl+plus (and Ctrl+=, and with Shift), Ctrl+minus, Ctrl+0 and Ctrl with the wheel
# (one step a notch; the wheel alone scrolls the page) walk the browser's steps (25 to 500 percent) and stop at the ends; the page really lays out at
# the zoom (its width narrows as it is zoomed in); the level shows in the panel's foot for a moment ("110%") and then
# the page's size is back; and the zoom is kept for the site, so a reload and another page of the same site show it,
# a page of another site (localhost, where the pages are 127.0.0.1) is at 100 percent, and going back finds the
# first site still zoomed. Real keys and wheel go through the window, which is not shown; the pages are served from this
# machine. Needs the release build and python3. PANEL_MODE=window runs it with the page in the window's own scene.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
mkdir -p "$work/served"
serve "$work/served"
sed "s|NAME|A|g; s|OTHERFILE|b.html|; s|PORT|$port|" "$here/page_zoom/page.html" > "$work/served/a.html"
sed "s|NAME|B|g; s|OTHERFILE|a.html|; s|PORT|$port|" "$here/page_zoom/page.html" > "$work/served/b.html"
sed "s|NAME|C|g; s|OTHERFILE|c.html|; s|PORT|$port|" "$here/page_zoom/page.html" > "$work/served/c.html"
python3 -I - "$work/gen.json" "$port" <<'PYEOF'
import json, sys
CTRL, SHIFT = 67108864, 33554432
PORT = sys.argv[2]
steps = [{"wait": 3500}]
def go(address):
    # A page is reached by typing its address: where a link is drawn is not the point here, and a window that is not
    # shown draws no frames, so a page in its scene does not lay out again until it is shown.
    steps.extend([{"pageButton": "address", "wait": 300}, {"panelHostType": address, "wait": 300}, {"panelKey": [16777220, 0, ""], "wait": 1800}])
def click(x, y, wait=1500):
    steps.extend([{"hostPointer": [0, x, y], "wait": 100}, {"hostPointer": [1, x, y], "wait": 60}, {"hostPointer": [2, x, y], "wait": wait}])
def key(k, mods, text, wait=400): steps.append({"panelKey": [k, mods, text], "wait": wait})
def look(name): steps.append({"pageFacts": f"OUT/{name}.json"}); steps.append({"panelProps": [f"OUT/{name}-page.json", ["title", "address"]]})
click(150, 400, 400)
look("z0")
key(61, CTRL, "=");               look("equal")
key(43, CTRL | SHIFT, "+");       look("plus")
key(45, CTRL, "-");               look("minus")
key(48, CTRL, "0");               look("zero")
steps.append({"pageWheel": [-3, 150, 400], "wait": 800}); look("plain-wheel")
steps.append({"pageWheel": [3, 150, 400], "wait": 800})
steps.append({"pageWheel": [3, 150, 400, CTRL], "wait": 500}); look("wheel-up")
steps.append({"pageWheel": [-2, 150, 400, CTRL], "wait": 500}); look("wheel-down")
steps.append({"wait": 2200}); look("settled")
key(16777268, 0, "", 1500);      look("reloaded")
go(f"http://127.0.0.1:{PORT}/b.html"); look("same-site")
go(f"http://localhost:{PORT}/c.html");  look("other-site")
key(16777234, 134217728, "", 1500); look("back")
for _ in range(10): key(61, CTRL, "=", 150)
look("max")
for _ in range(17): key(45, CTRL, "-", 150)
look("min")
steps.append({"quit": True})
json.dump(steps, open(sys.argv[1], "w"), indent=1)
PYEOF
page_run "$work/gen.json" "http://127.0.0.1:$port/a.html"
python3 -I - "$work" "$port" <<'PYEOF'
import json, os, sys, pathlib, re
work = pathlib.Path(sys.argv[1]); port = sys.argv[2]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def zoom(name): return round(facts(name).get("zoom", 0), 2)
def top(name):
    m = re.search(r"top:(\d+)", str(facts(name + "-page").get("title", "")))
    return int(m.group(1)) if m else 0
def inner(name):
    m = re.search(r"inner:(\d+)", str(facts(name + "-page").get("title", "")))
    return int(m.group(1)) if m else 0
check(zoom("z0") == 1, f"a page starts at 100 percent, got {zoom('z0')}")
check(zoom("equal") == 1.1 and facts("equal").get("footNote") == "110%", f"Ctrl+= zooms in a step and the foot says 110%, got {zoom('equal')} and {facts('equal').get('footNote')!r}")
check(zoom("plus") == 1.25, f"Ctrl+Shift+plus zooms in the next step, got {zoom('plus')}")
check(zoom("minus") == 1.1, f"Ctrl+minus zooms out a step, got {zoom('minus')}")
# (A window that is not shown draws no frames, and a page in its scene does not scroll; page_cursor.sh shows the window
# on a desktop of its own and proves the wheel there.)
check(zoom("plain-wheel") == 1 and (top("plain-wheel") > 0 or os.environ.get("PANEL_MODE") == "window"), f"the wheel without Ctrl scrolls the page and leaves the zoom, got {zoom('plain-wheel')} and {top('plain-wheel')} down")
check(zoom("zero") == 1, f"Ctrl+0 is 100 percent, got {zoom('zero')}")
check(zoom("wheel-up") == 1.5, f"Ctrl and three notches up are three steps, got {zoom('wheel-up')}")
check(zoom("wheel-down") == 1.1, f"Ctrl and two notches down are two steps, got {zoom('wheel-down')}")
# (A window that is not shown draws no frames, so a page in its scene does not lay out again until it is shown.)
if not os.environ.get("PANEL_MODE"):
    check(inner("z0") > 0 and abs(inner("wheel-down") - inner("z0") / 1.1) <= 2, f"the page lays out at the zoom, got {inner('z0')} wide at 100 percent and {inner('wheel-down')} at 110")
settled = facts("settled")
check(settled.get("zoomShown") is False and "×" in str(settled.get("footNote")), f"the level goes from the foot after a moment and the page's size is back, got {settled.get('footNote')!r}")
check(zoom("reloaded") == 1.1, f"a reload keeps the site's zoom, got {zoom('reloaded')}")
check(str(facts("same-site-page").get("address", "")).endswith("/b.html") and zoom("same-site") == 1.1, f"another page of the same site is at the site's zoom, got {facts('same-site-page').get('address')} at {zoom('same-site')}")
check(str(facts("other-site-page").get("address", "")).startswith(f"http://localhost:{port}/") and zoom("other-site") == 1, f"a page of another site is at 100 percent, got {facts('other-site-page').get('address')} at {zoom('other-site')}")
check(str(facts("back-page").get("address", "")).startswith(f"http://127.0.0.1:{port}/") and zoom("back") == 1.1, f"going back finds the first site still zoomed, got {facts('back-page').get('address')} at {zoom('back')}")
check(zoom("max") == 5, f"zoom stops at 500 percent, got {zoom('max')}")
check(zoom("min") == 0.25, f"zoom stops at 25 percent, got {zoom('min')}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the Browser page zooms in the browser's steps by keys and the wheel, shows the level, and keeps it for the site")
PYEOF
