# Stands in for Claude Code in the column check: speaks the Model Context Protocol over HTTP to the server the
# terminal was pointed at (the file in ECTOSHELL_MCP), opens things in the column's panels, and posts the edits Claude
# Code's hooks would report. Run it INSIDE the app's terminal: `client.py <step> <pages folder>`. Each step is a
# thing that gives a closed panel something new: a picture (Media), a page (Browser), a chart (Chart), an edit
# (Changes). "open" does all four, and "all" does them again.
import json, os, struct, sys, urllib.request, zlib
server = json.load(open(os.environ["ECTOSHELL_MCP"]))["mcpServers"]["ectoshell"]
settings = json.load(open(os.environ["ECTOSHELL_SETTINGS"]))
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
def call(tool, arguments):
    reply = rpc("tools/call", {"name": tool, "arguments": arguments})
    result = reply.get("result", {})
    text = result.get("content", [{}])[0].get("text", json.dumps(reply.get("error")))
    print("CALL", tool, "failed" if result.get("isError", True) else "done", "|", text, flush=True)
def post(event):
    url = settings["hooks"]["Stop"][0]["hooks"][0]["url"]
    request = urllib.request.Request(url, data=json.dumps(event).encode(), headers={"Content-Type": "application/json", "Authorization": "Bearer " + os.environ["ECTOSHELL_TOKEN"]})
    return json.load(urllib.request.urlopen(request, timeout=5))
def png(path, width, height):
    rows = b"".join(b"\x00" + bytes(v for x in range(width) for v in (x * 255 // width, y * 255 // height, 120)) for y in range(height))
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))
def edit(name, number):
    # A file Claude changes, as the hooks report it: the tool is announced, the file changes, the tool is done.
    os.makedirs("site", exist_ok=True)
    path = os.path.abspath("site/" + name)
    open(path, "w").write("one\ntwo\n")
    post({"hook_event_name": "PreToolUse", "tool_name": "Edit", "cwd": os.getcwd(), "tool_input": {"file_path": path}})
    open(path, "w").write("one\ntwo\n" + "more\n" * number)
    post({"hook_event_name": "PostToolUse", "tool_name": "Edit", "cwd": os.getcwd(), "tool_input": {"file_path": path}, "tool_response": {}})
def picture():
    png(os.getcwd() + "/reel.png", 640, 400)
    call("media_show", {"path": os.getcwd() + "/reel.png", "caption": "A picture for the column check"})
def page(name):
    call("browser_open", {"url": "file://" + sys.argv[2] + "/" + name})
def chart():
    weeks = [("Sep 28", 12), ("Oct 5", 31), ("Oct 12", 22), ("Oct 19", 44), ("Oct 26", 61)]
    spec = {"mark": "bar", "data": {"values": [{"Week of": w, "Commits": n} for w, n in weeks]},
            "encoding": {"x": {"field": "Week of", "type": "ordinal", "sort": None, "title": None}, "y": {"field": "Commits", "type": "quantitative", "title": None}}}
    call("chart_show", {"title": "Commits per week", "spec": spec})

step = sys.argv[1]
rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "check", "version": "0"}})
rpc("notifications/initialized", notify=True)
if step in ("open", "all"):
    picture(); page("a.html"); edit("notes-" + step + ".txt", 1); chart()
elif step == "browser":
    page("a.html")
elif step == "edit":
    edit("later.txt", 2)
print("CLIENT", step, "over", flush=True)
