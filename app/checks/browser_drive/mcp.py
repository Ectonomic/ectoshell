# Shared by the stand-ins that drive the Browser with the real Playwright MCP server (browser_drive/drive.py,
# browser_tabs/drive.py): it starts the server exactly as the terminal's MCP file says to (the "ectoshell-browser" entry)
# and speaks MCP to it over its input and output, and to Ectoshell's own server over HTTP. What a stand-in says goes to the
# terminal and to drive.txt in the folder it runs in.
import json, os, subprocess, sys, urllib.request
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
