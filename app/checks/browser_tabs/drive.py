# Stands in for Claude Code in browser_tabs.sh: works the Browser's tabs with the real Playwright MCP server's own tools. Where
# a person is to act, or the window is to be read, it prints WANT and waits for the file the check's steps write after.
import json, os, re, sys, time, urllib.request
here = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True  # (nothing is written beside the checks)
sys.path.insert(0, here + "/../browser_drive")
from mcp import call, post, record, rpc, say, server, show_chart
site = sys.argv[1]
def want(name):
    say("WANT", name)
    until = time.time() + 20
    while not os.path.exists(os.getcwd() + "/" + name) and time.time() < until: time.sleep(0.05)
    time.sleep(0.3)
row = re.compile(r"- (\d+):( \(current\))? \[(.*?)\]\((.*?)\)")
def tabs_in(text): return [{"index": int(i), "current": bool(c), "title": t, "url": u} for i, c, t, u in row.findall(text)]
out = {}
def keep(name, text):
    out[name] = {"tabs": tabs_in(text), "text": text}
    json.dump(out, open(os.getcwd() + "/lists.json", "w"), indent=1)
    return out[name]["tabs"]
def tabs(name, action="list", **more): return keep(name, call("browser_tabs", {"action": action, **more}))
# The list, asked for until it holds so many tabs (a person's tab takes a moment to open).
def tabs_until(name, count):
    until = time.time() + 15
    while True:
        seen = tabs(name)
        if len(seen) == count or time.time() > until: return seen
        time.sleep(0.2)
def at(seen, title): return next((t["index"] for t in seen if t["title"] == title), 99)
def open_page(address):
    reply = post({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "browser_open", "arguments": {"url": address}}})
    return reply.get("result", {}).get("content", [{}])[0].get("text", "")
def act(tool, words, **more):
    snapshot = call("browser_snapshot", {})
    found = re.search(words + r"[^\n]*\[ref=([^\]]+)\]", snapshot)
    wanted = next(t for t in listed if t["name"] == tool)["inputSchema"].get("properties", {})
    call(tool, {"element": words, ("target" if "target" in wanted else "ref"): found.group(1) if found else "none", **more})
    return call("browser_snapshot", {})

show_chart()
rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "check", "version": "0"}})
rpc("notifications/initialized", notify=True)
listed = rpc("tools/list")["result"]["tools"]

# 1. Every open tab, and the ones a person opens while the server is connected.
tabs("first")
want("person-opens")
seen = tabs_until("opened", 3)
# The boundary. Everything there is in that Chromium, read from its own port (the app prints it), and then what the server's
# own code tool is told when it asks the browser itself.
port = re.search(r"DevTools listening on ws://127\.0\.0\.1:(\d+)", open(os.getcwd() + "/app.log").read()).group(1)
with urllib.request.urlopen(f"http://127.0.0.1:{port}/json/list") as reply: out["everything"] = {"text": reply.read().decode()}
if any(t["name"] == "browser_run_code_unsafe" for t in listed):
    keep("asked", call("browser_run_code_unsafe", {"code": """async (page) => {
      const browser = page.context().browser(); const session = await browser.newBrowserCDPSession();
      const told = []; session.on('Target.attachedToTarget', e => told.push(e.targetInfo.url)); session.on('Target.targetCreated', e => told.push(e.targetInfo.url));
      const { targetInfos } = await session.send('Target.getTargets');
      await session.send('Target.setDiscoverTargets', { discover: true });
      await session.send('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: false, flatten: true });
      await page.waitForTimeout(500);
      await session.detach();
      return JSON.stringify({ targets: targetInfos.map(t => t.url), told, workers: page.context().serviceWorkers().map(w => w.url()) });
    }"""}))

# 2. Choosing one, and acting in it.
tabs("selected", "select", index=at(seen, "Second page"))
out["pressed"] = {"text": act("browser_click", 'button "Count me"')}
out["typed"] = {"text": act("browser_type", 'textbox "Name"', text="Ada")}
want("facts-selected.json")

# 3. A new one.
tabs("new", "new", url=site + "/third.html")
want("facts-new.json")
tabs("blank", "new")
want("facts-blank.json")
tabs("blank-closed", "close")
want("facts-blank-closed.json")

# 4. Closing: one by its number, which is the tab in front; one the person closes; the main page; and every one.
seen = tabs("again")
tabs("closed", "close", index=at(seen, "Third page"))
want("facts-closed.json")
want("person-closes")
seen = tabs_until("person-closed", 2)
tabs("main-selected", "select", index=at(seen, "Main page"))
tabs("main-closed", "close")
want("facts-main-closed.json")
out["reopened-said"] = {"text": open_page(site + "/fourth.html")}
seen = tabs_until("reopened", 2)
# (Claude's pointer rests after six seconds: it is put on the other tab just before it is needed here.)
out["pressed-again"] = {"text": act("browser_click", 'button "Count me"')}
tabs("reopened-selected", "select", index=at(seen, "Fourth page"))
out["reopened-read"] = {"text": act("browser_click", 'button "Press me"')}
want("facts-reopened.json")
tabs("last", "close")
tabs("none", "close")
want("facts-none.json")
# With no tab at all, a tool that needs a page has one made.
call("browser_navigate", {"url": site + "/third.html"})
tabs("made")
want("facts-made.json")
out["alone-said"] = {"text": open_page(site + "/fourth.html")}
time.sleep(1)
out["alone-read"] = {"text": call("browser_snapshot", {})}
tabs("alone")
server.stdin.close(); server.wait(timeout=10)
say("DRIVE over")
