# Stands in for Claude Code's MCP client in a check: speaks the Model Context Protocol over HTTP to the server the
# terminal was pointed at (the file in ECTOSHELL_MCP), and calls Ectoshell's tools. Run it INSIDE the app's terminal.
import json, os, struct, subprocess, sys, urllib.request, zlib
server = json.load(open(os.environ["ECTOSHELL_MCP"]))["mcpServers"]["ectoshell"]
assert server["type"] == "http" and server["headers"]["Authorization"] == "Bearer ${ECTOSHELL_TOKEN}", server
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

def png(path, width, height):
    """A small real picture: a gradient, written with nothing but the standard library."""
    rows = b"".join(b"\x00" + bytes(v for x in range(width) for v in (x * 255 // width, y * 255 // height, 120)) for y in range(height))
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))

here = os.getcwd()
step = sys.argv[1]
# Every line also goes to a file: the terminal wraps long lines, a file does not.
record = open(f"{here}/calls-{step}.txt", "w")
_print = print
def print(*parts, **options):
    _print(*parts, **options)
    record.write(" ".join(str(p) for p in parts) + "\n"); record.flush()
if step == "first":
    hello = rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "check", "version": "0"}})
    print("HELLO", hello["result"]["protocolVersion"], hello["result"]["serverInfo"]["name"], flush=True)
    rpc("notifications/initialized", notify=True)
    tools = [t["name"] for t in rpc("tools/list")["result"]["tools"]]
    print("TOOLS", " ".join(tools), flush=True)
    png(here + "/reel 6.png", 640, 400)
    call("panel_show", {"panel": "changes"})
    call("panel_show", {"panel": "attic"})
    call("media_show", {"path": here + "/no-such.png"})
    call("media_show", {"path": os.environ["ECTOSHELL_MCP"]})
    call("media_show", {"path": here + "/reel 6.png", "caption": "The reel at 6 seconds"})
elif step == "rest":
    # A two second silent test pattern, when ffmpeg is at hand to make one.
    made = subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=duration=2:size=320x180:rate=10", "-pix_fmt", "yuv420p", here + "/cut.mp4"]).returncode == 0 if any(
        os.access(os.path.join(d, "ffmpeg"), os.X_OK) for d in os.environ["PATH"].split(":")) else False
    print("VIDEO", "made" if made else "skipped", flush=True)
    if made:
        call("media_show", {"path": here + "/cut.mp4"})
    open(here + "/page.html", "w").write("<!doctype html><title>check</title><p>shown by browser_open</p>")
    call("browser_open", {"url": "page.html"})
    call("browser_open", {"url": "file://" + here + "/page.html"})
    # A chart of real numbers of this repository's kind (commits in each of seven weeks), then one that cannot be drawn.
    weeks = [("Sep 28", 12), ("Oct 5", 31), ("Oct 12", 22), ("Oct 19", 44), ("Oct 26", 61), ("Nov 2", 38), ("Nov 9", 17)]
    spec = {"mark": "bar", "data": {"values": [{"Week of": w, "Commits": n} for w, n in weeks]},
            "encoding": {"x": {"field": "Week of", "type": "ordinal", "sort": None, "title": None}, "y": {"field": "Commits", "type": "quantitative", "title": None}}}
    call("chart_show", {"title": "Commits per week", "spec": {"mark": "no-such-mark", "data": {"values": [{"a": 1}]}, "encoding": {"x": {"field": "a", "type": "quantitative"}}}})
    call("chart_show", {"title": "Rows from outside", "spec": {"mark": "bar", "data": {"url": "https://example.invalid/rows.json"}, "encoding": {"x": {"field": "a", "type": "quantitative"}}}})
    call("chart_show", {"title": "Commits per week", "spec": spec})
    call("panel_show", {"panel": "media"})
    call("panel_show", {"panel": "chart"})
print("CLIENT", step, "over", flush=True)
