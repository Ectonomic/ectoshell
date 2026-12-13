# Stands in for Claude Code in a check of pictures in the terminal. Run it INSIDE the app's terminal. It prints the
# lines Claude Code prints when it reads a picture and when it calls Ectoshell's media_show, posts the hooks Claude
# Code posts, and waits between stages for the check's steps to say go (a file named go1, go2 ... in the folder
# given as the first argument). Claude Code sends the terminal no picture, and neither does this.
import json, os, select, struct, sys, termios, time, tty, urllib.request, zlib

work = sys.argv[1]
settings = json.load(open(os.environ["ECTOSHELL_SETTINGS"]))
hook_url = settings["hooks"]["Stop"][0]["hooks"][0]["url"]


def post(event):
    request = urllib.request.Request(hook_url, data=json.dumps(event).encode(), headers={"Content-Type": "application/json", "Authorization": "Bearer " + os.environ["ECTOSHELL_TOKEN"]})
    urllib.request.urlopen(request, timeout=5).read()


def png(path, width, height, tint):
    """A small real picture, written with nothing but the standard library: a gradient."""
    rows = b"".join(b"\x00" + bytes(v for x in range(width) for v in ((x * 255 // width + tint) % 256, y * 255 // height, 140)) for y in range(height))
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def say(*lines):
    for line in lines:
        print(line, flush=True)


def wait_for(name):
    while not os.path.exists(os.path.join(work, name)):
        time.sleep(0.05)


def read(path, size):
    """What Claude Code prints for a Read of a picture, then the hook it posts when the read is done."""
    shown = os.path.relpath(path)
    say(f"● Read({shown})", f"  ⎿  Read image ({size:.1f}KB)", "")
    time.sleep(0.15)
    post({"hook_event_name": "PostToolUse", "tool_name": "Read", "tool_input": {"file_path": path}, "tool_response": {}})
    time.sleep(0.4)


def mcp_call(arguments):
    """Call Ectoshell's media_show tool the way Claude Code's MCP client does."""
    server = json.load(open(os.environ["ECTOSHELL_MCP"]))["mcpServers"]["ectoshell"]
    count = [0]

    def rpc(method, params=None, notify=False):
        count[0] += 1
        message = {"jsonrpc": "2.0", "method": method}
        if not notify:
            message["id"] = count[0]
        if params is not None:
            message["params"] = params
        request = urllib.request.Request(server["url"], data=json.dumps(message).encode(), headers={
            "Content-Type": "application/json", "Accept": "application/json, text/event-stream", "Authorization": "Bearer " + os.environ["ECTOSHELL_TOKEN"]})
        with urllib.request.urlopen(request, timeout=40) as reply:
            body = reply.read()
            return json.loads(body) if body else None
    rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "check", "version": "0"}})
    rpc("notifications/initialized", notify=True)
    reply = rpc("tools/call", {"name": "media_show", "arguments": arguments})
    return reply["result"]["content"][0]["text"]


shots = os.path.join(work, "shots")
os.makedirs(shots, exist_ok=True)
os.chdir(work)
pictures = [(os.path.join(shots, "reel-1.png"), 640, 400, 0), (os.path.join(shots, "reel-6.png"), 480, 480, 60), (os.path.join(shots, "reel-9.png"), 640, 360, 120)]
for path, w, h, tint in pictures:
    png(path, w, h, tint)

# Stage A: earlier output, three reads one after another, and text under them. (Few enough lines that the reads
# are in view from the top of everything kept: the terminal is shorter than the window by the writing box, which
# stays under a running program.)
say(*[f"filler {k}" for k in range(12)])
for path, w, h, tint in pictures:
    read(path, os.path.getsize(path) / 1000)
say("tail 1", "tail 2", "tail 3", "STAGE A done")
wait_for("go1")

# Stage B: a few more lines, which scroll everything up.
say(*[f"more {k}" for k in range(10)], "STAGE B done")
wait_for("go2")

# Stage C: enough lines to scroll the pictures' lines out of view.
say(*[f"more {k}" for k in range(10, 100)], "STAGE C done")
wait_for("go3")

# Stage D: a picture opened with media_show, as Claude Code prints the call and its result.
png(os.path.join(shots, "shown 2.png"), 560, 320, 200)
asked = os.path.join(shots, "shown 2.png")
say(f'● ectoshell - media_show (MCP)(path: "{asked}", caption: "The second cut")')
answer = mcp_call({"path": asked, "caption": "The second cut"})
say(f"  ⎿  {answer}", "", "after 1", "after 2", "after 3", "STAGE D done")
wait_for("go4")

# Stage E: a video, when ffmpeg made one.
video = os.path.join(shots, "cut.mp4")
import subprocess
made = subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=duration=2:size=320x180:rate=10", "-pix_fmt", "yuv420p", video]).returncode == 0 if any(
    os.access(os.path.join(d, "ffmpeg"), os.X_OK) for d in os.environ["PATH"].split(":")) else False
say(*[f"gap {k}" for k in range(8)])
if made:
    say(f'● ectoshell - media_show (MCP)(path: "{video}")')
    answer = mcp_call({"path": video})
    say(f"  ⎿  {answer}", "", "end 1", "end 2")
say("STAGE E " + ("made" if made else "skipped"))
wait_for("go5")

# Stage F: a program that asked for the mouse, with the pictures' rows in view. It writes what it is told.
fd = sys.stdin.fileno()
saved = termios.tcgetattr(fd)
tty.setraw(fd)
sys.stdout.write("\x1b[?1000h\x1b[?1006h")
sys.stdout.flush()
got = b""
sys.stdout.write("STAGE F ready\r\n")
sys.stdout.flush()
while b"q" not in got:
    if select.select([fd], [], [], 30)[0]:
        got += os.read(fd, 4096)
    else:
        break
sys.stdout.write("\x1b[?1000l\x1b[?1006l")
termios.tcsetattr(fd, termios.TCSADRAIN, saved)
open(os.path.join(work, "mouse.txt"), "w").write(repr(got))
say("STAGE F done")
wait_for("go6")

# Stage G: reads Claude Code folds into one line with no names in it, as Claude Code 2.1.325 was seen to print them
# on November 16, 2026. The hooks still name each file.
folded = [os.path.join(work, "shots", f"fold-{k}.png") for k in (1, 2)]
for k, path in enumerate(folded):
    png(path, 320, 180, 60 + 90 * k)
say(*[f"pad {k}" for k in range(8)], "  Read 2 files (ctrl+o to expand)", "")
time.sleep(0.15)
for path in folded:
    post({"hook_event_name": "PostToolUse", "tool_name": "Read", "tool_input": {"file_path": path}, "tool_response": {}})
time.sleep(0.4)
say("● Two gradients.", "STAGE G done")
wait_for("go7")

# Stage H: a call folded into a line with no names in it, and then Claude Code draws its last lines anew with lines
# added above them (a recap of the session, seen with Claude Code 2.1.334 on December 2, 2026): the same words land
# on lower rows.
png(os.path.join(shots, "shown 3.png"), 400, 300, 30)
last = ["  Called ectoshell (ctrl+o to expand)", "", "● Shown."]
say(*[f"lead {k}" for k in range(6)], *last)
mcp_call({"path": os.path.join(shots, "shown 3.png")})
time.sleep(0.8)
say("STAGE H placed")
wait_for("go8")
sys.stdout.write(f"\x1b[{len(last) + 1}A\r\x1b[J")
say("recap one", "recap two", "recap three", "", *last, "STAGE H done")
time.sleep(30)
