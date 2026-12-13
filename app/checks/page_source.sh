#!/usr/bin/env bash
# Check: a page's source opens in a new Browser tab of the same column. A page served from this machine has a marker in
# a comment that only its source holds; Ctrl+U (the real key through the window) and the page's menu ("View page source")
# open it. The window is not shown. It fails unless each opens a tab after the page, in front and with the keyboard, named
# "Source: <the page's title>", whose address is `view-source:` and the page's own and whose text holds the marker
# (the page's own text does not), the page itself stays where it was, Ctrl+U in the source's own tab opens nothing more,
# and a Browser with no page offers it switched off and opens nothing. Needs the release build and python3. PANEL_MODE=window
# runs it with the page in the window's own scene.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
mkdir -p "$work/served"
cp "$here/page_source/page.html" "$work/served/page.html"
serve "$work/served"
page_run "$here/page_source/steps.json" "http://127.0.0.1:$port/page.html"
cp "$work/app.log" "$work/app-page.log"
page_run "$here/page_source/blank.json" ""
cp "$work/app.log" "$work/app-blank.log"
python3 -I - "$work" "$port" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1]); port = sys.argv[2]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def keys(f): return [t["key"] for t in f.get("tabs", [])]
def names(f): return [t["name"] for t in f.get("tabs", [])]
opener = facts("s0-opener")
check("marker-7c1f" not in str((opener.get("primary") or {}).get("page", {}).get("evaluated", "")) and "Rendered words" in str((opener.get("primary") or {}).get("page", {}).get("evaluated", "")),
      f"the page's own text holds its words and not the marker, got {(opener.get('primary') or {}).get('page', {}).get('evaluated')!r}")
s1 = facts("s1-key")
check(keys(s1) == ["processes", "browser", "browser:1"], f"Ctrl+U opens a tab after the page, got {keys(s1)}")
check(s1.get("panel") == "browser:1" and s1.get("keysIn") == "browser:1", f"in front and with the keyboard, got {s1.get('panel')!r} {s1.get('keysIn')!r}")
check(names(s1)[-1:] == ["Source: Source me"], f"named for the page it shows, got {names(s1)}")
pages = s1.get("pages") or [{}]
check(pages[0].get("address") == f"view-source:http://127.0.0.1:{port}/page.html" and pages[0].get("source") is True, f"its address is the page's own with view-source:, got {pages[0].get('address')!r}")
check(str((s1.get("primary") or {}).get("address", "")).endswith("/page.html") and (s1.get("primary") or {}).get("title") == "Source me", f"the page itself stays where it was, got {s1.get('primary')}")
text = str(((facts("s1-text").get("pages") or [{}])[0].get("page") or {}).get("evaluated", ""))
check("marker-7c1f-in-the-source" in text and "<p id=" in text, f"the tab shows the page's source (its comment and its tags), got {text[:120]!r}")
s2 = facts("s2-again")
check(keys(s2) == keys(s1), f"Ctrl+U in a source's own tab opens nothing more, got {keys(s2)}")
menu = {i.get("key"): i for i in facts("menu").get("items") or []}
check(menu.get("source", {}).get("name") == "View page source" and menu.get("source", {}).get("keys") == "Ctrl U" and not menu.get("source", {}).get("off"),
      f"the page's menu offers View page source with its key, got {menu.get('source')}")
s3 = facts("s3-menu")
check(keys(s3) == ["processes", "browser", "browser:1", "browser:2"] and s3.get("panel") == "browser:2", f"the menu's choice opens a second tab in front, got {keys(s3)} {s3.get('panel')!r}")
blank = {i.get("key"): i.get("off") for i in facts("blank-menu").get("items") or []}
check(blank.get("source") is True, f"a Browser with no page offers it switched off, got {blank}")
b = facts("blank")
check(keys(b) == ["processes", "browser"], f"and Ctrl+U there opens nothing, got {keys(b)}")
for log_name in ("app-page.log", "app-blank.log"):
    log = [x for x in (work / log_name).read_text().splitlines() if x.strip() and "GBM is not supported" not in x and not x.startswith("DevTools listening on ")
           and "rejected by interface blink.mojom.Widget" not in x]  # the engine, now and then, as a source tab is made in the window's own scene
    check(not log, f"the app printed messages ({log_name}): " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: Ctrl+U and the menu open the page's source in a new tab of the column")
PYEOF
