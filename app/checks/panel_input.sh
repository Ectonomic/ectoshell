#!/usr/bin/env bash
# Check: the browser panel passes the mouse on to its page correctly, through the real window's whole path.
# Guards two faults found on November 15, 2026: presses counted as double and triple clicks (events passed on
# with no time), and drags reaching the page at the wrong place (the page grabbing the real mouse).
# Shows no window. Needs the release build and Node 22 or later.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
port=${ECTO_CHECK_PORT:-9347}
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
# PANEL_MODE=window puts the page in the window's own scene first (Qt's normal path); the default leaves it to the
# panel, which in a window that is never shown keeps the page in its own scene.
if [ -n "${PANEL_MODE:-}" ]; then
  python3 -I -c "import json,sys; s=json.load(open(sys.argv[1])); s.insert(0, {'panelMode': sys.argv[2], 'wait': 100}); json.dump(s, open(sys.argv[3], 'w'))" \
    "$here/panel_input/steps.json" "$PANEL_MODE" "$work/steps.json"
else
  cp "$here/panel_input/steps.json" "$work/steps.json"
fi
QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" ECTO_BROWSER="file://$here/panel_input/page.html" \
  QTWEBENGINE_REMOTE_DEBUGGING=127.0.0.1:$port timeout 60 "$app" > "$work/app.log" 2>&1 &
app_pid=$!
sleep 12.5   # the steps take about 11 seconds; the window stays up 6 more
result=0
node "$here/panel_input/read.mjs" "$port" || result=$?
wait "$app_pid" || true
# Qt's own complaints (a QML file that failed to load, a warning) fail the check too. Chromium's notice of its
# own startup notices are allowed by name below.
# Two lines are expected, both from Qt's browser as it starts with its debugging port open. Qt's notice that it
# allowed every origin to that port (a line naming remote-allow-origins) is not one of them.
expected='^$|DevTools listening|GBM is not supported with the current configuration'
if grep -v -E "$expected" "$work/app.log" | grep -q .; then
  echo "FAILED: the app printed messages:"; grep -v -E "$expected" "$work/app.log" | head -10
  result=1
fi
exit $result
