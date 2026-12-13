# Writes the steps of tooltips.sh and the pictures they show. Usage: steps.py <work folder>
import json, struct, subprocess, shutil, sys, zlib
work = sys.argv[1]
def png(path, width, height, shade):
    row = b"\x00" + bytes(shade) * width
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(row * height)) + chunk(b"IEND", b""))
png(work + "/one.png", 800, 500, (40, 110, 200))
png(work + "/two.png", 900, 600, (200, 110, 40))
video = bool(shutil.which("ffmpeg")) and subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=duration=2:size=320x180:rate=25", "-pix_fmt", "yuv420p", work + "/cut.mp4"]).returncode == 0
steps = []
def add(step, wait=0):
    if wait: step["wait"] = wait
    steps.append(step)
def controls(name): add({"controlFacts": f"{work}/controls-{name}.json"})
def rest(words, where, name):
    # The pointer comes onto the control: before the delay nothing shows, after it the tooltip does.
    add({"tipAway": True}, 200)
    add({"tipOn": [words, where]}, 250)
    add({"tipFacts": f"{work}/{name}-early.json"}, 700)
    add({"tipFacts": f"{work}/{name}.json"})
    if where == "settings": add({"tipAway": "settings"}, 200)
add({"wait": 2500})
controls("base")
# A shell, a picture pair and a video give the Media panel its buttons.
add({"addPanel": "media"}, 400)
add({"mediaAdd": [work + "/one.png", "picture"]}, 300)
add({"mediaAdd": [work + "/two.png", "picture"]}, 900)
if video:
    # The video is showing: the buttons that are a video's own.
    add({"mediaAdd": [work + "/cut.mp4", "video"]}, 2500)
    controls("media-video")
    rest("Full screen", "main", "media-full")
    rest("One frame on", "main", "media-frame")
    add({"media": {"key": 0x01000012}}, 500)
controls("media")
for key in ["browser", "chart", "changes", "processes"]:
    add({"addPanel": key}, 900)
    # The Browser panel's own bar is in the window's scene, where the real pointer reaches it.
    if key == "browser": add({"panelMode": "window"}, 600)
    controls(key)
add({"addPanel": "media"}, 600)
add({"settings": "open"}, 900)
controls("settings")
add({"tipAway": "settings"}, 200)
# What each one is called, found by its words, pressed on with the real pointer.
asks = [("Settings", "main", "settings"), ("New shell", "main", "plus"), ("Fold the shells", "main", "rail"), ("Fold the side panels", "main", "column"),
        ("Minimize", "main", "minimize"), ("Maximize", "main", "maximize"), ("Close", "main", "close"), ("Close panel", "main", "tab"), ("Add a panel", "main", "add"),
        ("Close", "settings", "settings-close"), ("Previous", "main", "media-previous"), ("Zoom in", "main", "media-zoom"), ("Point at something for Claude", "main", "media-point")]
for words, where, name in asks:
    rest(words, where, name)
# A press on a button that is on puts the tooltip away, and it stays away while the pointer stays. (The Media panel's
# Previous: it is on while the panel shows an item that has one before it.)
add({"tipAway": True}, 200)
add({"tipOn": ["Previous", "main"]}, 900)
add({"tipFacts": f"{work}/pressed-before.json"})
add({"tipOn": ["Previous", "main", "press"]}, 150)
add({"tipFacts": f"{work}/pressed-after.json"}, 1000)
add({"tipFacts": f"{work}/pressed-later.json"})
# The Browser panel's toolbar: the shortcuts of its buttons. A Browser with no page has Back, Forward and Reload switched
# off; each still says its name when the pointer rests on it, and a press on it leaves the tooltip as it was.
add({"addPanel": "browser"}, 900)
for words, name in [("Back", "back"), ("Forward", "forward"), ("Reload", "reload"), ("Open in your browser", "browser-open")]:
    rest(words, "main", name)
add({"tipAway": True}, 200)
add({"tipOn": ["Reload", "main"]}, 900)
add({"tipFacts": f"{work}/off-before.json"})
add({"tipOn": ["Reload", "main", "press"]}, 150)
add({"tipFacts": f"{work}/off-after.json"}, 1000)
# Leaving puts it away.
add({"tipOn": ["Add a panel", "main"]}, 900)
add({"tipFacts": f"{work}/left-before.json"})
add({"tipAway": True}, 150)
add({"tipFacts": f"{work}/left-after.json"})
add({"quit": True})
json.dump(steps, open(work + "/steps.json", "w"), indent=1)
print("yes" if video else "no")
