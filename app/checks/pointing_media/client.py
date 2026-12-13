# Stands in for Claude Code's MCP client in the pointing check of the Media and Chart panels: speaks the Model
# Context Protocol over HTTP to the server the terminal was pointed at (the file in ECTOSHELL_MCP), and shows a
# picture of known size, a video, and a chart of known rows. Run it INSIDE the app's terminal, as mcp_tools/client.py is.
import json, os, struct, subprocess, sys, urllib.request, zlib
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
def call(tool, arguments):
    reply = rpc("tools/call", {"name": tool, "arguments": arguments})
    result = reply.get("result", {})
    text = result.get("content", [{}])[0].get("text", json.dumps(reply.get("error")))
    print("CALL", tool, "failed" if result.get("isError", True) else "done", "|", text, flush=True)

def png(path, width, height):
    """A picture whose colors say where each pixel is: red grows to the right, green grows downward."""
    rows = b"".join(b"\x00" + bytes(v for x in range(width) for v in (x * 255 // width, y * 255 // height, 120)) for y in range(height))
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))

here = os.getcwd()
rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "check", "version": "0"}})
rpc("notifications/initialized", notify=True)
png(here + "/reel-6.png", 1000, 600)
# A two second silent test pattern, when ffmpeg is at hand to make one. It joins first, so the picture is the one showing.
made = subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=duration=2:size=320x180:rate=10", "-pix_fmt", "yuv420p", here + "/cut.mp4"]).returncode == 0 if any(
    os.access(os.path.join(d, "ffmpeg"), os.X_OK) for d in os.environ["PATH"].split(":")) else False
print("VIDEO", "made" if made else "skipped", flush=True)
if made:
    call("media_show", {"path": here + "/cut.mp4"})
call("media_show", {"path": here + "/reel-6.png", "caption": "The reel at 6 seconds"})
weeks = [("Sep 28", 12), ("Oct 5", 31), ("Oct 12", 22), ("Oct 19", 44), ("Oct 26", 61), ("Nov 2", 38), ("Nov 9", 17)]
spec = {"mark": "bar", "data": {"values": [{"Week of": w, "Commits": n} for w, n in weeks]},
        "encoding": {"x": {"field": "Week of", "type": "ordinal", "sort": None, "title": None}, "y": {"field": "Commits", "type": "quantitative", "title": None}}}
call("chart_show", {"title": "Commits per week", "spec": spec})
print("CLIENT over", flush=True)
