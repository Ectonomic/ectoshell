#!/usr/bin/env bash
# Check: the search and the session's hover card. Inside the app's own terminal a stand-in posts a turn's events
# (tasks, a subagent, a request for permission, edits) and two commands run in the background; then the steps open the
# search the way the title bar's box does, type, move, go to a command and to panels and to the session, and rest the
# pointer on the session's row. It fails unless the listed rows, the writing box's text, the open panel and the card's
# contents are right, and the app prints no messages. Shows no window and uses no Claude Code. Needs the release build
# and python3. Set KEEP=<folder> to keep the window's pictures.
#
# Not covered, because a window that is never shown has no focus window to deliver keys to: the real Ctrl Shift P key, the
# real press on the title bar's box, a press outside the search, and a real pointer resting on the row. The steps call
# the same functions those events call (SearchPalette.qml: open, close, handleKey; SessionCard.qml: pointerOn).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  # End the two sleeps the steps started: only this user's processes whose whole command line is one of them.
  for pid in $(pgrep -u "$(id -u)" -f '^sleep 307[12]$' || true); do
    kill "$pid" 2>/dev/null || true
  done
  if [ -n "${KEEP:-}" ]; then mkdir -p "$KEEP"; cp "$work"/*.png "$KEEP"/ 2>/dev/null || true; fi
  rm -rf "$work"
}
trap cleanup EXIT
sed "s|POST|$here/claude_hooks/post_turn.py|g; s|OUT|$work|g" "$here/search/steps.json" > "$work/steps.json"
(cd "$work" && QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I "$here/search/check.py" "$work"
