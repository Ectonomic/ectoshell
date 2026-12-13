# Writes the steps of media_view.sh, and the pictures and the video they show. Usage: steps.py <work folder>
import json, struct, subprocess, shutil, sys, zlib
work = sys.argv[1]
def png(path, width, height, shade):
    row = b"\x00" + bytes(shade) * width
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(row * height)) + chunk(b"IEND", b""))
png(work + "/before.png", 1600, 1000, (40, 110, 200))
png(work + "/after.png", 2000, 1250, (200, 110, 40))
video = bool(shutil.which("ffmpeg")) and subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=duration=2:size=320x180:rate=25", "-pix_fmt", "yuv420p", work + "/cut.mp4"]).returncode == 0
LEFT, RIGHT = 0x01000012, 0x01000014
steps = []
def add(step, wait=0):
    if wait: step["wait"] = wait
    steps.append(step)
def facts(name): add({"mediaPointFacts": f"{work}/{name}.json"})
add({"wait": 1500})
add({"addPanel": "media"}, 400)
add({"mediaAdd": [work + "/before.png", "picture"]}, 300)
facts("one")
add({"mediaAdd": [work + "/after.png", "picture"]}, 900)
facts("two")
add({"media": {"compare": True}}, 700); facts("split"); add({"grab": work + "/split.png"})
add({"media": {"zoom": 1}}, 500); facts("zoomed")
add({"media": {"drag": [300, 200]}}, 400); facts("moved"); add({"grab": work + "/moved.png"})
add({"media": {"compare": False}}, 400); facts("single")
add({"media": {"zoom": 0}}, 300)
add({"media": {"key": LEFT}}, 300); facts("left")
add({"media": {"key": LEFT}}, 300); facts("left-again")
add({"media": {"key": RIGHT}}, 300); facts("right")
if video:
    add({"mediaAdd": [work + "/cut.mp4", "video"]}, 2500); facts("video")
    add({"media": {"frame": True}}, 700); facts("frame-1")
    add({"media": {"frame": True}}, 700); facts("frame-2")
    add({"grab": work + "/video.png"})
add({"quit": True})
json.dump(steps, open(work + "/steps.json", "w"), indent=1)
print("yes" if video else "no")
