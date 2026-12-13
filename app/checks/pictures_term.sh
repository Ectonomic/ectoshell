#!/usr/bin/env bash
# Check: pictures and video drawn inside the terminal, under the line that read or opened them. Inside the app's own
# terminal a stand-in prints the lines Claude Code prints (a Read of a picture and its result line, a call of
# Ectoshell's media_show) and posts the hooks Claude Code posts. The terminal must make room under the right line
# without the program knowing, and draw the thumbnails there. It fails unless
#   - three reads one after another give one row of three thumbnails, five lines tall, under the last read's result
#     line;
#   - the rows under the gap have not moved and the rows above it moved up by exactly five lines, both as the
#     pointer maps them and as the scene was last painted;
#   - a press on the second thumbnail opens that picture in the Media panel;
#   - a press in the gap selects nothing, and a press on a row above the gap and one below it each select the text of
#     that row, and a drag from above to below selects the rows between with no gap in the text (the pointer mapping);
#   - a program that asked for the mouse is told the right rows for presses above and below the gap, and nothing for
#     a press in it;
#   - output that scrolls the lines up carries the row of pictures with them; it is gone when they leave the view and
#     back when the view scrolls up to them;
#   - a media_show call gets its row under its line, and a video its row with its length;
#   - the app prints no messages.
# Shows no window and uses no Claude Code. Needs the release build and python3; the video part runs when ffmpeg is
# installed. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.png "$work"/*.json "$work"/*.txt "$KEEP"/ 2>/dev/null || true; }; rm -rf "$work"' EXIT
sed "s|STAND|$here/pictures_term/stand_in.py|g; s|OUT|$work|g" "$here/pictures_term/steps.json" > "$work/steps.json"
(cd "$work" && XDG_CACHE_HOME="$work/cache" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 180 "$app" > "$work/app.log" 2>&1) || true
python3 -I "$here/pictures_term/check.py" "$work"
