# Stands in for Claude Code's MCP client in the chart builder check: speaks the Model Context Protocol over HTTP to
# the server the terminal was pointed at (the file in ECTOSHELL_MCP) and shows one bar chart of three known rows.
# Run it INSIDE the app's terminal, as mcp_tools/client.py is.
import json, os, urllib.request
server = json.load(open(os.environ["ECTOSHELL_MCP"]))["mcpServers"]["ectoshell"]
count = [0]
def rpc(method, params=None, notify=False):
    count[0] += 1
    message = {"jsonrpc": "2.0", "method": method}
    if not notify: message["id"] = count[0]
    if params is not None: message["params"] = params
    request = urllib.request.Request(server["url"], data=json.dumps(message).encode(), headers={
        "Content-Type": "application/json", "Accept": "application/json, text/event-stream",
        "Authorization": "Bearer " + os.environ["ECTOSHELL_TOKEN"]})
    with urllib.request.urlopen(request, timeout=40) as reply:
        body = reply.read()
        return json.loads(body) if body else None
rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "check", "version": "0"}})
rpc("notifications/initialized", notify=True)
reply = rpc("tools/call", {"name": "chart_show", "arguments": {"title": "Commits per week", "spec": {
    "mark": "bar",
    "data": {"values": [{"Week of": "Oct 26", "Commits": 61}, {"Week of": "Nov 2", "Commits": 38}, {"Week of": "Nov 9", "Commits": 17}]},
    "encoding": {"x": {"field": "Week of", "type": "nominal", "sort": None}, "y": {"field": "Commits", "type": "quantitative"}}}}})
result = reply.get("result", {})
print("CALL chart_show", "failed" if result.get("isError", True) else "done", flush=True)
