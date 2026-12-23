#!/usr/bin/env bash
# Check: Claude sees every open tab of its session's Browser, and can choose, open and close one. Inside the app's own
# terminal a stand-in (checks/browser_tabs/drive.py) starts the real, unmodified Playwright MCP server the way the terminal's
# MCP file says to and uses its own tools (`browser_tabs`, `browser_click`, `browser_type`, `browser_navigate`); the check's steps
# act as the person does, with the real pointer and keys, and read the window. It fails unless:
#   - the list holds the main page alone at first, then also the tabs the person opens while the server is connected (a link's
#     and a page's source), and no longer the one the person closes;
#   - choosing a tab brings it to the front, and the press and the typing after it land in that page; Claude's pointer is drawn
#     on that tab alone, and on another once Claude acts there;
#   - a new tab is a Browser tab in the window, in front, with the address asked for (or blank, named "New tab");
#   - closing a tab closes the window's, and the tab the server goes on with comes forward; the main page closes alone, the
#     other tabs stay, and Ectoshell's `browser_open` then opens a page that can be chosen, and says that other tabs are open;
#   - with no tab left, a tool that needs a page gets one, and `browser_open` goes on in the same tab.
# The boundary: the same Chromium also holds a chart, the main page's inspector, and a second session's two tabs and the service
# worker of their site (the check reads the browser's own list to know that they are there). The server must never be told of
# any of them, in any list or by the browser when its code tool asks it directly.
# Shows no window and uses no Claude Code. Needs the release build, python3 and `playwright-mcp` on PATH.
set -euo pipefail
source "$(dirname "$0")/page_run.inc"
mkdir -p "$work/served"; cp "$here"/browser_tabs/served/* "$work/served/"
serve "$work/served"
# (Playwright's sockets need a short folder name; see browser_drive.sh.)
sockets="${XDG_RUNTIME_DIR:-$work}/ecto-pw-tabs"; mkdir -p "$sockets"
trap 'cleanup; rm -rf "$sockets"' EXIT
sed "s|DRIVE|$here/browser_tabs/drive.py|; s|SITE|http://127.0.0.1:$port|g" "$here/browser_tabs/steps.json" > "$work/tabs-steps.json"
page_env="PWTEST_SOCKETS_DIR=$sockets" PAGE_TIMEOUT=170 page_run "$work/tabs-steps.json" "http://127.0.0.1:$port/main.html"
[ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.txt "$work"/*.log "$KEEP"/ 2>/dev/null || true; }
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def read(name):
    try: return json.loads((work / name).read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
lines = (work / "drive.txt").read_text().splitlines() if (work / "drive.txt").exists() else []
if "DRIVE no-server" in lines:
    sys.exit("FAILED: the Playwright MCP server is not installed (no playwright-mcp on PATH), so nothing was driven")
check("DRIVE over" in lines, "the drive must come to its end, it got to: " + " | ".join(l for l in lines if l.startswith(("CALL", "WANT")))[-200:])
failed = [l for l in lines if l.startswith("CALL") and l.endswith("failed")]
check(not failed, f"every tool call works, got {failed}")
lists = read("lists.json")
def rows(name): return (lists.get(name) or {}).get("tabs", [])
def titles(name): return [t["title"] for t in rows(name)]
def current(name): return next((t["title"] for t in rows(name) if t["current"]), None)
def text(name): return (lists.get(name) or {}).get("text", "")
def facts(name): return read(f"facts-{name}.json")
def keys(f): return [t["key"] for t in f.get("tabs", []) if t["key"].startswith("browser")]
def page(f, key): return f.get("primary") if key == "browser" else next((p for p in f.get("pages", []) if p["key"] == key), None)
def address(f, key): return str((page(f, key) or {}).get("address", ""))
def pointer(f, key): return ((page(f, key) or {}).get("page") or {}).get("claude") or {}

# 1. Every open tab. (The server gives a page's source no title, and the address of the page it is the source of.)
check(titles("first") == ["Main page"], f"with one tab open the list holds that tab, got {titles('first')}")
check(titles("opened") == ["Main page", "Second page", ""], f"a link's tab and a source's tab the person opened after are listed, got {titles('opened')}")
check("Source: Main page" in [t["name"] for t in facts("selected").get("tabs", [])], "the third tab is the page's source")

# 2. Choosing one.
f = facts("selected")
check(current("selected") == "Second page", f"the chosen tab is the current one, got {current('selected')!r}")
check(f.get("panel") == "browser:1" and address(f, "browser:1").endswith("/second.html"), f"and the window brings it to the front, got {f.get('panel')!r}")
check("pressed 1" in text("pressed"), "a press lands in the chosen page")
check("typed Ada" in text("typed"), "and so does typing")
# 5. Claude's pointer.
on = {key: pointer(f, key) for key in keys(f)}
check(on.get("browser:1", {}).get("shown") is True and on["browser:1"].get("on") == "Count me", f"Claude's pointer is drawn on that tab and names the button, got {on.get('browser:1')}")
check(all(not seen.get("shown") and seen.get("at") is None for key, seen in on.items() if key != "browser:1") and len(on) == 3, f"and on no other, got {on}")
f = facts("reopened")
check("pressed 2" in text("pressed-again"), "(the tab before was acted in just now)")
check(pointer(f, "browser").get("shown") is True and pointer(f, "browser").get("on") == "Press me" and pointer(f, "browser:1").get("shown") is False,
      f"once Claude acts in another tab the pointer is there and no longer on the one before, got {pointer(f, 'browser')} and {pointer(f, 'browser:1')}")

# 3. A new one.
f = facts("new")
check(current("new") == "Third page" and f.get("panel") == "browser:3" and address(f, "browser:3").endswith("/third.html"),
      f"a new tab is a tab of the window, in front, at its address, got {current('new')!r} {f.get('panel')!r} {address(f, 'browser:3')!r}")
f = facts("blank")
check(len(rows("blank")) == 5 and f.get("panel") == "browser:4" and "New tab" in [t["name"] for t in f.get("tabs", [])], f"a new tab with no address is blank, got {titles('blank')} {f.get('panel')!r}")
check(current("blank-closed") == "Third page" and len(rows("blank-closed")) == 4, f"and closes again, got {titles('blank-closed')}")
# (The panel beside the closed one is another tab: the window must bring forward the one the server goes on with.)
check(facts("blank-closed").get("panel") == "browser:3", f"and the tab the server goes on with comes forward, got {facts('blank-closed').get('panel')!r}")

# 4. Closing.
f = facts("closed")
check("Third page" not in titles("closed") and keys(f) == ["browser", "browser:1", "browser:2"], f"closing a tab closes the window's, got {titles('closed')} {keys(f)}")
check(current("closed") == "" and f.get("panel") == "browser:2", f"and the tab the server goes on with is the one in front, got {current('closed')!r} {f.get('panel')!r}")
check(titles("person-closed") == ["Main page", "Second page"], f"a tab the person closed is gone from the list, got {titles('person-closed')}")
f = facts("main-closed")
check(titles("main-closed") == ["Second page"] and keys(f) == ["browser:1"] and f.get("panel") == "browser:1",
      f"the main page closes alone and the tab the server goes on with comes forward, got {titles('main-closed')} {keys(f)} {f.get('panel')!r}")
check("select this page" in text("reopened-said"), f"browser_open says that the tools may be on another tab, got {text('reopened-said')!r}")
f = facts("reopened")
check(titles("reopened") == ["Second page", "Fourth page"] and current("reopened-selected") == "Fourth page" and f.get("panel") == "browser" and "Pressed once" in text("reopened-read"),
      f"and opens the page, which can be chosen and used, got {titles('reopened')} {f.get('panel')!r}")
check("No open tabs" in text("none") and keys(facts("none")) == [], f"every tab can be closed, got {text('none')[:80]!r} {keys(facts('none'))}")
f = facts("made")
check(titles("made") == ["Third page"] and keys(f) == ["browser"] and f.get("panel") == "browser", f"and a tool that needs a page then has the window make one, got {titles('made')} {keys(f)}")
check(titles("alone") == ["Fourth page"] and "The fourth page" in text("alone-read") and "select this page" not in text("alone-said"), f"which browser_open goes on in, got {titles('alone')}")

# The boundary.
everything = text("everything")
theirs = facts("theirs")
there = {"the chart": "Hidden chart" in everything or "/chart" in everything, "the inspector": "devtools://devtools" in everything, "the other session's first tab": "/theirs.html" in everything,
         "the other session's second tab": "/theirs2.html" in everything, "their service worker": "their-worker.js" in everything}
check(all(there.values()) and "CHART done" in lines, f"all that must stay unseen must be there to be seen, got {there}")
check(text("asked").count("main.html") >= 2, f"the browser answers the code tool with this session's tabs, got {text('asked')[:300]!r}")
told = "\n".join(entry.get("text", "") for name, entry in lists.items() if name != "everything") + "\n" + "\n".join(l for l in lines if not l.startswith("CHART"))
for word in ("Hidden chart", "/chart", "devtools://", "theirs", "Their", "their-worker"):
    check(word not in told, f"the server was told of {word!r}, which is not a tab of this session")
for name in lists:
    if rows(name): check(all(t["title"] in ("Main page", "Second page", "Third page", "Fourth page", "") for t in rows(name)), f"{name}: an unknown tab is listed, got {titles(name)}")
log = [x for x in (work / "app.log").read_text().splitlines() if "qrc:" in x or x.startswith("ectoshell:")]
check(not log, "the window printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the Playwright MCP server lists every tab of this session's Browser as tabs come and go, chooses, opens and closes them in the window, and is told of no chart, inspector or page of another session")
PYEOF
