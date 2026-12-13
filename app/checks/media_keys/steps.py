# Writes the steps of media_keys.sh, and the picture and the video they show. Usage: steps.py <work folder>
# Prints "yes" when the video could be made (ffmpeg is installed), else "no" and writes no steps.
# The video has no sound track, and the panel is muted before it is played: nothing is ever heard.
import json, shutil, struct, subprocess, sys, zlib
work = sys.argv[1]
def png(path, width, height, shade):
    row = b"\x00" + bytes(shade) * width
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(row * height)) + chunk(b"IEND", b""))
made = shutil.which("ffmpeg") and subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=duration=30:size=160x90:rate=10", "-pix_fmt", "yuv420p", f"{work}/long.mp4"]).returncode == 0
if not made:
    print("no"); sys.exit(0)
png(f"{work}/still.png", 400, 300, (40, 110, 200))
SPACE, LEFT, RIGHT, SHIFT = 0x20, 0x01000012, 0x01000014, 0x02000000
steps = []
def add(step, wait=0):
    if wait: step["wait"] = wait
    steps.append(step)
def facts(name): add({"mediaPointFacts": f"{work}/{name}.json"})
def key(k, mods=0, text="", wait=500): add({"winKey": [k, mods, text]}, wait)
add({"wait": 1500})
add({"addPanel": "media"}, 400)
add({"mediaAdd": [f"{work}/still.png", "picture"]}, 400)
add({"mediaAdd": [f"{work}/long.mp4", "video"]}, 2000)
add({"mediaFocus": True}, 200)
add({"media": {"muted": True}})
facts("start")
key(SPACE, 0, " ", 900); facts("space-plays")
key(SPACE, 0, " ", 600); facts("space-pauses")
key(RIGHT, SHIFT); facts("seek-1")
key(RIGHT, SHIFT); facts("seek-2")
key(LEFT, SHIFT); facts("seek-back")
key(LEFT, SHIFT); key(LEFT, SHIFT); key(LEFT, SHIFT); facts("seek-start")
key(LEFT); facts("left")
key(SPACE, 0, " "); facts("space-on-picture")
key(LEFT, SHIFT); facts("shift-left-on-picture")
key(RIGHT); facts("right")
add({"quit": True})
json.dump(steps, open(f"{work}/steps.json", "w"), indent=1)
print("yes")
