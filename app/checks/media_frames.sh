#!/usr/bin/env bash
# Check: a video that is not playing shows its picture. Two videos (made here with ffmpeg: "not run" without it) are
# opened in a window that is never shown, and the window's own picture is read: the stage and each video's thumbnail
# in the strip are counted for colored pixels (the test pictures are all colors; the panel's own ground is gray).
# It fails unless a video never played shows its first frame in the stage and in its thumbnail; a video played a
# moment and paused shows the frame it stopped on (at a time past its start); full screen shows that frame in the
# full screen window (the panel's own window then); leaving full screen puts the frame back in the column with both
# thumbnails; and the other video, never played, shows its first frame in the stage and then in full screen. The
# video is played with the panel muted and has no sound track: nothing is heard, and no check uses the speakers. The
# app prints nothing. Needs the release build, python3 and ffmpeg. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.png "$KEEP"/ 2>/dev/null; }; rm -rf "$work"' EXIT
video=$(python3 -I "$here/media_frames/steps.py" "$work")
if [ "$video" != yes ]; then echo "not run: no ffmpeg to make a video with"; exit 0; fi
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, struct, sys, pathlib, zlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def picture(name):
    """The window's picture: (width, height, a function from a row to its bytes, bytes per pixel)."""
    d = (work / f"{name}.png").read_bytes(); at = 8; chunks = []
    while at < len(d):
        n, kind = struct.unpack(">I4s", d[at:at + 8]); chunks.append((kind, d[at + 8:at + 8 + n])); at += 12 + n
    w, h, depth, color = struct.unpack(">IIBB", chunks[0][1][:10])
    bpp = {2: 3, 6: 4}[color]; stride = w * bpp
    raw = zlib.decompress(b"".join(c for k, c in chunks if k == b"IDAT"))
    rows, prev = [], bytearray(stride)
    for y in range(h):
        f = raw[y * (stride + 1)]; line = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        if f == 2:
            line = bytearray((a + b) & 255 for a, b in zip(line, prev))
        elif f != 0:
            for i in range(stride):
                a = line[i - bpp] if i >= bpp else 0; b = prev[i]; c = prev[i - bpp] if i >= bpp else 0
                if f == 1: line[i] = (line[i] + a) & 255
                elif f == 3: line[i] = (line[i] + (a + b) // 2) & 255
                elif f == 4:
                    p = a + b - c; pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                    line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(line); prev = line
    return w, h, rows, bpp
def colored(name, rect, room):
    """The share of the rectangle (in the window's logical pixels) drawn in a color: the video's picture, not the gray of the panel."""
    w, h, rows, bpp = picture(name)
    k = w / room
    x0, y0, x1, y1 = int(rect[0] * k), int(rect[1] * k), int((rect[0] + rect[2]) * k), int((rect[1] + rect[3]) * k)
    lit = total = 0
    for y in range(max(0, y0), min(h, y1)):
        row = rows[y]
        for x in range(max(0, x0), min(w, x1)):
            p = row[x * bpp:x * bpp + 3]
            total += 1
            if max(p) - min(p) >= 60: lit += 1
    return lit / total if total else 0
def look(name, what, stage=True, thumbs=()):
    f = facts(name)
    room = f.get("windowWidth") or 1
    if stage:
        share = colored(name, f.get("stageInWindow", [0, 0, 0, 0]), room)
        check(share >= 0.05, f"{what}: the stage shows the video's picture, colored share {share:.3f}")
    for t in f.get("thumbs", []):
        if t["name"] in thumbs:
            share = colored(name, t["rect"], room)
            check(share >= 0.1, f"{what}: the thumbnail of {t['name']} shows the video's picture, colored share {share:.3f}")
    return f
both = ("one.mp4", "two.mp4")
f = look("opened", "a video opened and never played", thumbs=both)
check(f.get("name") == "two.mp4" and len(f.get("thumbs", [])) == 2, f"two videos are in the strip with the second showing, got {f.get('name')!r} and {len(f.get('thumbs', []))} thumbnails")
p = look("paused", "a video played a moment and paused", thumbs=both)
check(p.get("playing") is False and p.get("positionMs", 0) > 300, f"it was played and is paused past its start, got playing {p.get('playing')} at {p.get('positionMs')} ms")
fp = look("paused-full", "a paused video in full screen", thumbs=())
check(fp.get("full") is True and fp.get("positionMs", 0) > 300, f"the paused video is full screen and still past its start, got full {fp.get('full')} at {fp.get('positionMs')} ms")
l = look("paused-left", "after leaving full screen", thumbs=both)
check(l.get("full") is False and l.get("positionMs", 0) > 300, f"the panel is back in the column with the video where it was, got full {l.get('full')} at {l.get('positionMs')} ms")
o = look("other", "the other video, never played", thumbs=both)
check(o.get("name") == "one.mp4" and o.get("positionMs", 1) < 200, f"the first video is showing at its start, got {o.get('name')!r} at {o.get('positionMs')} ms")
look("other-full", "the other video in full screen", thumbs=())
look("other-left", "the other video after leaving full screen", thumbs=both)
q = look("quick", "a picture and two videos pushed one right after the other", thumbs=both)
check(q.get("name") == "two.mp4" and q.get("count") == 3 and q.get("positionMs", 1) < 200 and q.get("playing") is False, f"the last video shows at its start and is not playing, got {q.get('name')!r} of {q.get('count')} at {q.get('positionMs')} ms")
sp = look("spaced", "a picture and two videos pushed a moment apart", thumbs=both)
check(sp.get("name") == "two.mp4" and sp.get("count") == 3 and sp.get("positionMs", 1) < 200 and sp.get("playing") is False, f"the last video shows at its start and is not playing, got {sp.get('name')!r} of {sp.get('count')} at {sp.get('positionMs')} ms")
log = [x for x in (work / "run.log").read_text().splitlines() if x.strip() and "GBM is not supported" not in x]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a video that is not playing shows its picture: its first frame, the frame it stopped on, in full screen and back, with its thumbnail in the strip")
PYEOF
