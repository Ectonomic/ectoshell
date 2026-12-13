# Stands in for Claude Code in a check of the Browser panel's tools: starts the Playwright MCP server exactly as
# the terminal's MCP file says to (the "ectoshell-browser" entry), speaks MCP to it over its input and output,
# and drives the page in the panel. Run it INSIDE the app's terminal, after a page is open in the panel.
import json, os, re, subprocess, sys, urllib.request
servers = json.load(open(os.environ["ECTOSHELL_MCP"]))["mcpServers"]
entry = servers.get("ectoshell-browser")
record = open(os.getcwd() + "/drive.txt", "w")
def say(*parts):
    line = " ".join(str(p) for p in parts)
    print(line[:300], flush=True); record.write(line + "\n"); record.flush()
if entry is None:
    say("DRIVE no-server"); say("DRIVE over"); sys.exit(0)
server = subprocess.Popen([entry["command"]] + entry["args"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=open(os.getcwd() + "/drive-server.log", "w"))
count = [0]
def rpc(method, params=None, notify=False):
    count[0] += 1
    message = {"jsonrpc": "2.0", "method": method}
    if not notify: message["id"] = count[0]
    if params is not None: message["params"] = params
    server.stdin.write((json.dumps(message) + "\n").encode()); server.stdin.flush()
    if notify: return None
    while True:
        line = server.stdout.readline()
        if not line: raise SystemExit("the server closed: " + open(os.getcwd() + "/drive-server.log").read()[-600:])
        reply = json.loads(line)
        if reply.get("id") == count[0]: return reply
def call(tool, arguments):
    reply = rpc("tools/call", {"name": tool, "arguments": arguments})
    result = reply.get("result", {})
    text = "\n".join(part.get("text", "") for part in result.get("content", []) if part.get("type") == "text") or json.dumps(reply.get("error"))
    say("CALL", tool, "failed" if result.get("isError") or "error" in reply else "done")
    record.write(text + "\n=====\n"); record.flush()
    return text
# The app has a second page in the same browser before Playwright connects: a chart, shown through Ectoshell's own
# MCP server (the way checks/chart_builder/client.py does). Playwright's tools must not see it.
def post(message):
    request = urllib.request.Request(servers["ectoshell"]["url"], data=json.dumps(message).encode(), headers={
        "Content-Type": "application/json", "Accept": "application/json, text/event-stream",
        "Authorization": "Bearer " + os.environ["ECTOSHELL_TOKEN"]})
    with urllib.request.urlopen(request, timeout=40) as reply:
        body = reply.read()
        return json.loads(body) if body else None
def show_chart():
    post({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "check", "version": "0"}}})
    post({"jsonrpc": "2.0", "method": "notifications/initialized"})
    reply = post({"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "chart_show", "arguments": {"title": "Hidden chart", "spec": {
        "mark": "bar", "data": {"values": [{"Week of": "Oct 26", "Commits": 61}, {"Week of": "Nov 2", "Commits": 38}]},
        "encoding": {"x": {"field": "Week of", "type": "nominal"}, "y": {"field": "Commits", "type": "quantitative"}}}}}})
    say("CHART", "failed" if reply.get("result", {}).get("isError", True) else "done")
show_chart()
rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "check", "version": "0"}})
rpc("notifications/initialized", notify=True)
listed = rpc("tools/list")["result"]["tools"]
tools = [t["name"] for t in listed]
say("TOOLS", len(tools))
# ECTO_DRIVE_LATE names a page to open only now: Playwright has already been used while the panel had no page, as
# when Claude calls a Playwright tool before (or beside) Ectoshell's browser_open. Its later calls must reach the page.
late = os.environ.get("ECTO_DRIVE_LATE")
if late:
    early = rpc("tools/call", {"name": "browser_snapshot", "arguments": {}})
    say("EARLY", "failed" if early.get("result", {}).get("isError") or "error" in early else "done")
    opened = post({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "browser_open", "arguments": {"url": late}}})
    say("OPENED", "failed" if opened.get("result", {}).get("isError", True) else "done")
    import time; time.sleep(3)
# The tabs Playwright's tools see: the Browser panel's page and no other. The server's own list, one line a tab.
tabs = call("browser_tabs", {"action": "list"})
rows = [line for line in tabs.splitlines() if re.match(r"\s*-\s*\d+:", line)]
say("TABS", len(rows))
for row in rows:
    say("TAB", row.strip())
snapshot = call("browser_snapshot", {})
# The page's button, by the reference the snapshot gives it.
found = re.search(r'button "Count me"[^\n]*\[ref=([^\]]+)\]', snapshot)
say("BUTTON", found.group(1) if found else "not-found")
if found:
    # The name of the argument that takes the reference has changed between versions of the server ("ref",
    # then "target"); the server's own description of the tool says which.
    wanted = next(t for t in listed if t["name"] == "browser_click")["inputSchema"].get("properties", {})
    arguments = {"element": "Count me button"}
    arguments["target" if "target" in wanted else "ref"] = found.group(1)
    call("browser_click", arguments)
    after = call("browser_snapshot", {})
    say("AFTER", "pressed 1" if "pressed 1" in after else "unchanged")
shot = rpc("tools/call", {"name": "browser_take_screenshot", "arguments": {}})
kinds = [part.get("type") for part in shot.get("result", {}).get("content", [])]
say("SHOT", "failed" if shot.get("result", {}).get("isError") or "error" in shot else "done", ",".join(kinds))
record.write(json.dumps(shot)[:1500] + "\n=====\n")
server.stdin.close(); server.wait(timeout=10)
say("DRIVE over")
