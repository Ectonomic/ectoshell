# Writes the steps of media_frames.sh, and the two videos they show. Usage: steps.py <work folder>
# Prints "yes" when the videos could be made (ffmpeg is installed), else "no" and writes no steps.
# The videos have no sound track, and the panel is muted before anything is played: nothing is ever heard.
import json, shutil, struct, subprocess, sys, zlib
work = sys.argv[1]
def make(name, source):
    return subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", source, "-pix_fmt", "yuv420p", f"{work}/{name}"]).returncode == 0
if not (shutil.which("ffmpeg") and make("one.mp4", "testsrc=duration=3:size=320x180:rate=25") and make("two.mp4", "smptebars=duration=3:size=320x180:rate=25")):
    print("no"); sys.exit(0)
def png(path, width, height, shade):
    row = b"\x00" + bytes(shade) * width
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(row * height)) + chunk(b"IEND", b""))
png(f"{work}/still.png", 400, 300, (40, 110, 200))
steps = []
def add(step, wait=0):
    if wait: step["wait"] = wait
    steps.append(step)
def look(name):
    add({"mediaPointFacts": f"{work}/{name}.json"})
    add({"mediaGrab": f"{work}/{name}.png"})
add({"wait": 1500})
add({"addPanel": "media"}, 400)
add({"mediaAdd": [f"{work}/one.mp4", "video"]}, 600)
add({"mediaAdd": [f"{work}/two.mp4", "video"]}, 2500)
add({"mediaFocus": True}, 200)
add({"media": {"muted": True}})
look("opened")
add({"media": {"play": True}}, 900)
add({"media": {"pause": True}}, 700)
look("paused")
add({"mediaPress": ["fullButton"]}, 1800)
look("paused-full")
add({"mediaPress": ["fullButton"]}, 1800)
look("paused-left")
# The other video, never played: its own first frame, in the column and then full screen.
add({"media": {"at": 0}}, 1200)
look("other")
add({"mediaPress": ["fullButton"]}, 1800)
look("other-full")
add({"mediaPress": ["fullButton"]}, 1800)
look("other-left")
# Several items arriving one right after the other, as Claude's media_show brings them: the Media tab is closed, then a
# picture and the two videos are pushed with no pause between them. The video that ends up showing, at its start and not
# playing, shows its first frame, wherever the others were in their loading.
add({"colPointer": [0, "close:media", 20]}, 60); add({"colPointer": [1, "close:media", 20]}, 60); add({"colPointer": [2, "close:media", 20]}, 600)
for path in ("still.png", "one.mp4", "two.mp4"):
    add({"tool": ["media_show", {"path": f"{work}/{path}"}]})
add({"wait": 2500})
look("quick")
# The same a moment apart, the way two of Claude's calls follow each other.
add({"colPointer": [0, "close:media", 20]}, 60); add({"colPointer": [1, "close:media", 20]}, 60); add({"colPointer": [2, "close:media", 20]}, 600)
for path in ("still.png", "one.mp4", "two.mp4"):
    add({"tool": ["media_show", {"path": f"{work}/{path}"}]}, 150)
add({"wait": 2500})
look("spaced")
add({"quit": True})
json.dump(steps, open(f"{work}/steps.json", "w"), indent=1)
print("yes")
