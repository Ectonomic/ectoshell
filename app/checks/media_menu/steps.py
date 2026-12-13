# Writes the steps of media_menu.sh, and the picture and the video they show. Usage: steps.py <work folder>
# Prints "yes" when a video could be made as well (ffmpeg is installed), else "no": the steps then have no video.
import json, shutil, struct, subprocess, sys, zlib
work = sys.argv[1]
def png(path, width, height, shade):
    row = b"\x00" + bytes(shade) * width
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(row * height)) + chunk(b"IEND", b""))
png(f"{work}/still.png", 400, 300, (40, 110, 200))
video = bool(shutil.which("ffmpeg")) and subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=duration=2:size=160x90:rate=10", "-pix_fmt", "yuv420p", f"{work}/short.mp4"]).returncode == 0
steps = []
def add(step, wait=0):
    if wait: step["wait"] = wait
    steps.append(step)
def media(name): add({"mediaFacts": f"{work}/{name}.json"})
def menu(name): add({"menuFacts": f"{work}/{name}.json"})
add({"wait": 1500})
add({"addPanel": "media"}, 400)
# Nothing to open or copy before there is something showing.
add({"mediaMenu": True}, 300); menu("empty")
add({"mediaAdd": [f"{work}/still.png", "picture"]}, 500)
add({"mediaMenu": True}, 300); menu("picture-menu")
add({"menuPress": 1}, 300); media("copied"); menu("after-copy")
# The desktop refuses: the foot says so, from the menu and from the button at the bar's end.
add({"outsideRefused": True})
add({"mediaMenu": True}, 300); add({"menuPress": 0}, 300); media("refused-menu")
add({"outsideRefused": False})
add({"mediaPress": ["outsideButton"]}, 300); media("opened-button")
add({"outsideRefused": True})
add({"mediaPress": ["outsideButton"]}, 300); media("refused-button")
if video:
    add({"mediaAdd": [f"{work}/short.mp4", "video"]}, 1500)
    add({"mediaMenu": True}, 300); menu("video-menu")
    add({"menuPress": 2}, 800); add({"fullFacts": f"{work}/full.json"}); media("video-full")
    add({"mediaMenu": True}, 300); menu("full-menu")
    add({"menuPress": 2}, 800); add({"fullFacts": f"{work}/left.json"})
add({"quit": True})
json.dump(steps, open(f"{work}/steps.json", "w"), indent=1)
print("yes" if video else "no")
