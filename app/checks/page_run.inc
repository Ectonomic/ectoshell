#!/usr/bin/env bash
# Shared by the Browser page's checks (page_outside.sh, page_keys.sh, ...): source it, then call `page_run`.
#
#   source "$(dirname "$0")/page_run.inc"
#   serve "$here/page_x/served"          # optional: a server on 127.0.0.1 of the check's own; sets $port
#   page_run "$here/page_x/steps.json" "http://127.0.0.1:$port/page.html"
#
# It makes the check's own folder ($work, with a home folder in it), turns the steps' `OUT` into that folder (and, with
# PANEL_MODE set, runs them with the page in that scene), starts the release build with no window shown, a settings
# file and a shell history of its own, the browser told to resolve no name but this machine's, and Qt's messages on
# the terminal (so the app printing anything is seen in `$work/app.log`). The person's own folders are never read:
# the home folder is the check's, and a downloads folder that the desktop's settings name is left out.
here=$(cd "$(dirname "${BASH_SOURCE[1]}")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
server=""
cleanup() {
  [ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.json "$work"/*.png "$KEEP"/ 2>/dev/null; }
  # Only the server this script started.
  [ -n "$server" ] && kill "$server" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT
mkdir -p "$work/home"

# A server on 127.0.0.1 for a folder, on a free port ($port).
serve() {
  port=$(python3 -I -c "import socket; s=socket.socket(); s.bind(('127.0.0.1',0)); print(s.getsockname()[1])")
  python3 -I -m http.server "$port" --bind 127.0.0.1 --directory "$1" > /dev/null 2>&1 &
  server=$!
}

# Run the app on a page with a list of steps. Extra environment for the app: `page_env` (words for `env`).
page_run() {
  local steps=$1 address=$2
  if [ -n "${PANEL_MODE:-}" ] && grep -q PANELMODE "$steps"; then
    # (Steps that make their own panel say where the mode is to be set.)
    sed "s|OUT|$work|g; s|PANELMODE|{ \"panelMode\": \"$PANEL_MODE\", \"wait\": 500 },|" "$steps" > "$work/steps.json"
  elif [ -n "${PANEL_MODE:-}" ]; then
    sed "s|OUT|$work|g; 2i { \"panelMode\": \"$PANEL_MODE\", \"wait\": 500 }," "$steps" > "$work/steps.json"
  else
    sed "s|OUT|$work|g; s|PANELMODE||" "$steps" > "$work/steps.json"
  fi
  (cd "$work" && env -u XDG_CONFIG_HOME -u XDG_DOWNLOAD_DIR HOME="$work/home" HISTFILE= ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" \
     QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND, EXCLUDE localhost, EXCLUDE 127.0.0.1"' ECTO_BROWSER="$address" ${page_env:-} \
     QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout "${PAGE_TIMEOUT:-90}" "$app" > "$work/app.log" 2>&1) || true
}
