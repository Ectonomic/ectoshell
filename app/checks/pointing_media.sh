#!/usr/bin/env bash
# Check: pointing in the Media panel and in the Chart panel. With the pointer button on, a press on a picture marks
# that spot and Claude is told where in the picture it is (as shares of the picture's own width and height, and in
# its pixels) whatever the zoom, the drag and the quarter turns show; a press on a video does the same with the
# moment it is paused at; a press on a bar of a chart marks the bar and Claude is told the chart's title and the
# bar's own values; a press on nothing marks nothing. Inside the app's terminal a stand-in MCP client shows a
# picture, a video and a chart, and a stand-in named "claude" (the one of pointing.sh) writes down what it is given.
# Shows no window and uses no Claude Code. Needs the release build and python3; the video part runs when ffmpeg is
# installed, and never plays it. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  # End the stand-in if it outlived the app: only this user's processes whose command line names this check's folder.
  for pid in $(pgrep -u "$(id -u)" -f "$here/pointing/claude $work" || true); do kill "$pid" 2>/dev/null || true; done
  [ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT
python3 -I "$here/pointing_media/steps.py" "$work" "$here/pointing/claude" "$here/pointing_media/client.py" > "$work/steps.json"
mkdir "$work/site"
(cd "$work/site" && XDG_CACHE_HOME="$work/cache" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 150 "$app" > "$work/app.log" 2>&1) || true
python3 -I "$here/pointing_media/verify.py" "$work" "$(command -v ffmpeg >/dev/null && echo yes || echo no)"
