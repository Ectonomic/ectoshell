# Writes the media steps of full_screen.sh, and the picture and the video they show. Usage: media_steps.py <work folder>
# Prints "yes" when a video could be made (ffmpeg is installed), else "no" and writes no steps.
import json, struct, subprocess, shutil, sys, zlib
work = sys.argv[1]
def png(path, width, height, shade):
    row = b"\x00" + bytes(shade) * width
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(row * height)) + chunk(b"IEND", b""))
video = bool(shutil.which("ffmpeg")) and subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=duration=2:size=320x180:rate=25", "-pix_fmt", "yuv420p", work + "/cut.mp4"]).returncode == 0
if not video:
    print("no"); sys.exit(0)
png(work + "/before.png", 1600, 1000, (40, 110, 200))
F, ESC = 70, 0x01000000
steps = []
def add(step, wait=0):
    if wait: step["wait"] = wait
    steps.append(step)
def facts(name):
    add({"mediaPointFacts": f"{work}/{name}.json"}); add({"fullFacts": f"{work}/{name}-full.json"})
add({"wait": 1500})
add({"addPanel": "media"}, 400)
add({"mediaAdd": [work + "/before.png", "picture"]}, 300)
add({"mediaAdd": [work + "/cut.mp4", "video"]}, 2500)
add({"mediaFocus": True}, 200)
facts("before")
add({"winKey": [F, 0, "f"]}, 900); facts("f-full"); add({"grab": work + "/f-full.png"})
add({"fullKey": [ESC, 0, ""]}, 900); facts("esc-left")
add({"mediaPress": ["fullButton"]}, 900); facts("button-full")
add({"mediaPress": ["fullButton"]}, 900); facts("button-left")
add({"quit": True})
json.dump(steps, open(work + "/media_steps.json", "w"), indent=1)
print("yes")
