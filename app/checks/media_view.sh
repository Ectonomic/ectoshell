#!/usr/bin/env bash
# Check: the Media panel's viewer. Two pictures of different sizes (and a video, when ffmpeg is installed to make
# one) are opened in a window that is never shown. It fails unless: Compare is offered only once there is a second
# picture; switched on it sets the picture before beside the one showing, each in its own half at one zoom; at
# full size the small map shows with only part of the picture outlined; moving one picture moves the other the same
# share of its own way, and the small map's outline with it; the arrow keys go to the last and the next and stop
# at the ends; what joins the session's media afterward is still the one shown; a video's own frame rate sets the step of the frame button, each press holds the video one frame
# on, and the strip shows the video's first frame. The video is never played. Uses no Claude Code; the person's
# settings are not touched. Needs the release build and python3. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
video=$(python3 -I "$here/media_view/steps.py" "$work")
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" "$video" <<'PYEOF'
import json, sys, pathlib
work, video = pathlib.Path(sys.argv[1]), sys.argv[2] == "yes"
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
near = lambda a, b, by: abs(a - b) <= by
one, two = facts("one"), facts("two")
check(one.get("compareOffered") is False and two.get("compareOffered") is True and two.get("split") is False,
      f"Compare is offered once there is a second picture, and is off until asked for, got {one.get('compareOffered')} then {two.get('compareOffered')} split {two.get('split')}")
check(two.get("mini", {}).get("shown") is False, "a picture that fits its pane has no small map")
s = facts("split")
left, right = (s.get("panes") or [[0] * 6, [0] * 6])
check(s.get("split") is True and s.get("against") == 0 and s.get("name") == "after.png", f"Compare sets the picture before beside the one showing, got split {s.get('split')} beside {s.get('against')} showing {s.get('name')!r}")
check(left[0] == 0 and near(left[1], right[1], 1) and near(right[0], left[1], 1) and left[1] > 100, f"each has its own half of the panel, got left {left[:2]} right {right[:2]}")
check(left[5] == 1600 and right[5] == 2000 and near(left[4] / 1600, right[4] / 2000, 0.001) and right[4] <= right[1],
      f"both are drawn at one zoom, at which the one showing fits its half, got {left[4]} of {left[5]} and {right[4]} of {right[5]} in {right[1]}")
z = facts("zoomed")
view = z.get("mini", {}).get("view") or [0, 0, 0, 0]
check(z.get("mini", {}).get("shown") is True and z.get("scale") == 1 and 0 < view[2] - view[0] < 0.6 and 0 < view[3] - view[1] < 1,
      f"at full size the small map shows, with part of the picture outlined, got {z.get('mini')} at {z.get('scale')}")
m = facts("moved")
ml, mr = (m.get("panes") or [[0] * 6, [0] * 6])
share = lambda pane: pane[2] / (pane[4] + 32 - pane[1]) if pane[4] + 32 - pane[1] > 0 else -1
check(mr[2] == 300 and ml[2] > 0 and near(share(ml), share(mr), 0.01), f"moving one picture moves the other the same share of its own way, got {share(ml):.3f} and {share(mr):.3f} (left at {ml[2]}, right at {mr[2]})")
mview = m.get("mini", {}).get("view") or [0, 0, 0, 0]
check(mview[0] > view[0] + 0.05 or (view[0] > 0.05 and mview[0] != view[0]), f"the small map's outline moves with the picture, got {view} then {mview}")
single = facts("single")
check(single.get("split") is False and (single.get("panes") or [[], [1]])[1][0] == 0, "Compare switched off gives the picture the whole panel again")
check((facts("left").get("at"), facts("left-again").get("at"), facts("right").get("at")) == (0, 0, 1), f"the arrow keys go to the last and the next and stop at the end, got {facts('left').get('at')} {facts('left-again').get('at')} {facts('right').get('at')}")
if video:
    v, f1, f2 = facts("video"), facts("frame-1"), facts("frame-2")
    check(v.get("at") == 2 and v.get("name") == "cut.mp4", f"a video that joins after the arrow keys were used is the one showing, got {v.get('name')!r} at {v.get('at')}")
    check(v.get("kind") == "video" and v.get("playing") is False and near(v.get("frameMs", 0), 40, 0.5) and v.get("frameOffered") is True,
          f"a video of 25 frames a second has a frame step of 40 milliseconds, got {v.get('frameMs')} offered {v.get('frameOffered')} playing {v.get('playing')}")
    check(near(f1.get("positionMs", -1), v.get("positionMs", 0) + 40, 25) and near(f2.get("positionMs", -1), v.get("positionMs", 0) + 80, 25) and f2.get("playing") is False,
          f"each press of the frame button holds the video one frame on, got {v.get('positionMs')} then {f1.get('positionMs')} then {f2.get('positionMs')}")
    check(f2.get("stills") == 1, f"the strip shows the video's first frame, got {f2.get('stills')} shown")
log = [x for x in (work / "run.log").read_text().splitlines() if x.strip()]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: Compare sets two pictures side by side at one zoom and moves them together, the small map shows what is in view, the arrow keys step through" + (", and a video steps a frame at a time with its first frame in the strip" if video else "; no ffmpeg, so no video"))
PYEOF
