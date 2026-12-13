#!/usr/bin/env bash
# Check: a video's still picture (the thumbnail's picture in the terminal, `cpp/video_stills.h`) is made once and kept
# as a file, so the next start of the app finds it and reads no video. Two videos are made here with ffmpeg ("not
# run" without it) and the app is started four times on one cache folder of the check's own, with no window shown:
#   1. both videos' pictures are made: each a PNG in the cache, at most 400 pixels tall, of the video's shape (16:9 and
#      4:3), holding its first frame (bars of many colors, not a flat tile), with the video's length;
#   2. a second start finds both in their files, the same files, with the same length and shape, and makes none;
#   3. after one video is written again (another length, so another file), that one is made anew and the other found;
#   4. a file that is not a video, and a video that is not there, are answered as failures, and nothing is left behind.
# The app prints nothing (but the video library's own words on the file that is not a video). Needs the release build, python3 and ffmpeg. No sound: the videos have no sound track and
# the reader gives the player no audio output.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
command -v ffmpeg > /dev/null || { echo "not run: no ffmpeg to make a video with"; exit 0; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/cache" "$work/videos"
make() { ffmpeg -v error -y -f lavfi -i "testsrc=duration=$2:size=$3:rate=10" -pix_fmt yuv420p "$work/videos/$1"; }
make wide.mp4 2 320x180
make square.mp4 3 320x240
echo "not a video" > "$work/videos/words.mp4"

run() {
  local name=$1; shift
  python3 -I - "$work" "$name" "$@" <<'PYEOF'
import json, sys
work, name, videos = sys.argv[1], sys.argv[2], sys.argv[3:]
steps = [{"wait": 1500}]
for i, v in enumerate(videos):
    steps.append({"videoStill": [v if v.startswith("/") else f"{work}/videos/{v}", f"{work}/{name}-{i}.json"]})
steps += [{"wait": 6000}, {"quit": True}]
open(f"{work}/{name}.steps.json", "w").write(json.dumps(steps))
PYEOF
  (cd "$work" && HOME="$work/home" XDG_CACHE_HOME="$work/cache" ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 \
     ECTO_HIDE_WINDOW=1 ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/$name.steps.json" timeout 60 "$app" > "$work/$name.log" 2>&1) || true
}

run first wide.mp4 square.mp4
run second wide.mp4 square.mp4
sleep 1.1
make square.mp4 4 320x240
run third wide.mp4 square.mp4
run fourth words.mp4 "$work/videos/gone.mp4"

python3 -I - "$work" <<'PYEOF'
import json, os, subprocess, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def answer(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: no answer was written ({e})"); return {}
def png_size(path):
    head = open(path, "rb").read(24)
    return (int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")) if head[:8] == b"\x89PNG\r\n\x1a\n" else (0, 0)
def spread(path):
    gray = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-vf", "scale=8:8", "-f", "rawvideo", "-pix_fmt", "gray", "-"], capture_output=True).stdout
    return max(gray) - min(gray) if len(gray) == 64 else 0
cache = str(work / "cache") + "/"
shapes = {0: (16 / 9, 2000), 1: (4 / 3, 3000)}

first = [answer(f"first-{i}") for i in range(2)]
for i, a in enumerate(first):
    if not a: continue
    aspect, length = shapes[i]
    path = a.get("image", "").removeprefix("file://")
    check(a.get("ok") and a.get("from") == "made", f"start 1, video {i}: the picture must be made, got {a}")
    check(path.startswith(cache) and os.path.isfile(path), f"start 1, video {i}: the picture must be a file in the app's cache, got {path!r}")
    check(abs(a.get("aspect", 0) - aspect) < 0.02, f"start 1, video {i}: the shape must be the video's ({aspect:.3f}), got {a.get('aspect')}")
    check(abs(a.get("duration", 0) - length) <= 300, f"start 1, video {i}: the length must be the video's ({length} ms), got {a.get('duration')}")
    if os.path.isfile(path):
        w, h = png_size(path)
        check(0 < h <= 400 and abs(w / h - aspect) < 0.02, f"start 1, video {i}: the file must be a PNG at most 400 tall of the video's shape, got {w}x{h}")
        check(spread(path) > 60, f"start 1, video {i}: the file must hold the video's first frame, not a flat tile")
check(len(first) == 2 and first[0].get("image") != first[1].get("image"), "start 1: two videos must have two files")

second = [answer(f"second-{i}") for i in range(2)]
for i, (a, b) in enumerate(zip(first, second)):
    if not (a and b): continue
    check(b.get("ok") and b.get("from") == "file", f"start 2, video {i}: the picture must be found in its file, not made again, got {b.get('from')}")
    check(b.get("image") == a.get("image"), f"start 2, video {i}: the same file must be found, got {b.get('image')} for {a.get('image')}")
    check(abs(b.get("duration", 0) - a.get("duration", -1)) < 1 and abs(b.get("aspect", 0) - a.get("aspect", -1)) < 0.01,
          f"start 2, video {i}: the length and shape must be kept with the file, got {b.get('duration')} and {b.get('aspect')}")

third = [answer(f"third-{i}") for i in range(2)]
if third[0] and third[1] and first[1]:
    check(third[0].get("from") == "file" and third[0].get("image") == first[0].get("image"), f"start 3: the video left alone must be found, got {third[0].get('from')}")
    check(third[1].get("from") == "made" and third[1].get("image") != first[1].get("image"), f"start 3: the video written again must be made anew in a new file, got {third[1].get('from')} {third[1].get('image')}")
    check(abs(third[1].get("duration", 0) - 4000) <= 300, f"start 3: the new picture must carry the new length (4000 ms), got {third[1].get('duration')}")

fourth = [answer(f"fourth-{i}") for i in range(2)]
for i, what in enumerate(["a file that is not a video", "a video that is not there"]):
    if fourth[i]:
        check(fourth[i].get("ok") is False, f"start 4: {what} must be answered as a failure, got {fourth[i]}")
folder = (first[0] or {}).get("folder", "")
check(folder.startswith(cache), f"the pictures' folder must be in the app's cache, got {folder!r}")
left = sorted(p.name for p in pathlib.Path(folder).iterdir()) if folder and os.path.isdir(folder) else []
check(len(left) == 3 and all(n.endswith(".png") for n in left), f"the pictures' folder must hold the three pictures made and nothing else, got {left}")

for name in ["first", "second", "third", "fourth"]:
    lines = (work / f"{name}.log").read_text(errors="replace").splitlines()
    # (The video library says why it cannot read the file that is not a video; that is its own word on a bad file.)
    if name == "fourth":
        lines = [l for l in lines if not (l.startswith("[mov,mp4") or l.startswith("qt.multimedia.ffmpeg.mediadataholder: Could not open media"))]
    log = "\n".join(lines).strip()
    check(log == "", f"start {name}: the app must print nothing, got: {log[:400]}")

if failures:
    print("FAIL: video stills"); [print("  -", f) for f in failures]; sys.exit(1)
print("ok: a video's still picture is made once, kept as a file and found by the next start")
PYEOF
