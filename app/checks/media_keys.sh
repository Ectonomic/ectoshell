#!/usr/bin/env bash
# Check: the Media panel's keys, sent as real key events to the window once the panel has the keyboard. A picture and
# a video of thirty seconds (made here with ffmpeg: "not run" without it) are opened in a window that is never shown.
# It fails unless Space plays the video and then pauses it; Shift Right moves a paused video on by five seconds and
# Shift Left back by five, stopping at the start, with the video still the one showing; Left and Right still show the
# last and the next item of the session; and on a picture Space does nothing and Shift Left shows no other item.
# The video has no sound track and the panel is muted before it is played: nothing is heard. The app prints nothing.
# Needs the release build, python3 and ffmpeg.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
video=$(python3 -I "$here/media_keys/steps.py" "$work")
if [ "$video" != yes ]; then echo "not run: no ffmpeg to make a video with"; exit 0; fi
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
near = lambda a, b, by: abs(a - b) <= by
s, plays, pauses = facts("start"), facts("space-plays"), facts("space-pauses")
check(s.get("name") == "long.mp4" and s.get("playing") is False and s.get("keys") is True, f"the video shows, is not playing and the panel has the keys, got {s.get('name')!r} playing {s.get('playing')} keys {s.get('keys')}")
check(plays.get("playing") is True and plays.get("positionMs", 0) > 100, f"Space plays the video, got playing {plays.get('playing')} at {plays.get('positionMs')} ms")
check(pauses.get("playing") is False and pauses.get("positionMs", 0) > plays.get("positionMs", 0) - 1, f"Space again pauses it, got playing {pauses.get('playing')}")
at = pauses.get("positionMs", 0)
a, b, back, start = facts("seek-1"), facts("seek-2"), facts("seek-back"), facts("seek-start")
check(near(a.get("positionMs", -1), at + 5000, 400) and a.get("playing") is False and a.get("name") == "long.mp4", f"Shift Right moves a paused video on by five seconds, got {a.get('positionMs')} from {at}")
check(near(b.get("positionMs", -1), at + 10000, 400), f"and again, got {b.get('positionMs')} from {at}")
check(near(back.get("positionMs", -1), at + 5000, 400) and back.get("name") == "long.mp4", f"Shift Left moves it back by five seconds, got {back.get('positionMs')}")
check(start.get("positionMs", 99999) <= 100 and start.get("name") == "long.mp4", f"Shift Left stops at the start, got {start.get('positionMs')}")
left, onpic, shiftpic, right = facts("left"), facts("space-on-picture"), facts("shift-left-on-picture"), facts("right")
check(left.get("at") == 0 and left.get("kind") == "picture", f"Left shows the last item, got {left.get('at')} {left.get('kind')}")
check(onpic.get("at") == 0 and onpic.get("playing") is False, f"Space on a picture does nothing, got {onpic.get('at')} playing {onpic.get('playing')}")
check(shiftpic.get("at") == 0, f"Shift Left on a picture shows no other item, got {shiftpic.get('at')}")
check(right.get("at") == 1 and right.get("kind") == "video", f"Right shows the next item, got {right.get('at')} {right.get('kind')}")
log = [x for x in (work / "run.log").read_text().splitlines() if x.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: Space plays and pauses the video showing, Shift Right and Left move it five seconds, and Left and Right still show the last and the next item")
PYEOF
