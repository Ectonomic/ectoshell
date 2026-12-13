#!/usr/bin/env bash
# Records one of the README's animated pictures: runs the app with no window shown in a made-up home folder, in the
# made-up bakery site (make_demo_site.py), with the real Claude Code started without the person's own settings,
# instructions, hooks or MCP servers, and turns the frames into a GIF.
# Usage: record.sh <name> <out.gif> [<work folder>]
# Needs: the release build, Claude Code signed in (CLAUDE_BIN, default `claude` on PATH), ffmpeg, python3 with PIL.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../../app/target/release/ectoshell
name=$1 out=$2 work=${3:-/tmp/ectoshell-readme}
claude_bin=${CLAUDE_BIN:-$(command -v claude)}
[ -x "$app" ] || { echo "build the app first"; exit 2; }
[ -n "$claude_bin" ] || { echo "Claude Code is not on PATH (or set CLAUDE_BIN)"; exit 2; }

mkdir -p "$work/home" "$work/bin" "$work/cache"
: > "$work/home/.bashrc"
site=$work/fernbrook
[ -d "$site" ] || python3 -I "$here/make_demo_site.py" "$site"

# What Claude Code may do without asking in each picture (the first shows its permission card, so it allows nothing).
case $name in
  hero|warm) allow= ;;
  *) allow="mcp__ectoshell mcp__ectoshell-browser Read Glob Grep Task Agent Bash(ls:*) Bash(wc:*) Bash(cat:*) Bash(git log:*) Bash(git diff:*) Bash(git status:*) Bash(git -C:*)" ;;
esac
# Claude Code keeps its sign-in in the real home folder, and is told to load none of the user's own settings.
# Every value goes into the wrapper quoted for the shell, as the tool names hold parentheses and stars.
args=(--setting-sources project,local --strict-mcp-config --permission-mode default)
[ -n "$allow" ] && args+=(--allowedTools "$allow")
{ echo '#!/bin/sh'; echo 'export DISABLE_AUTOUPDATER=1'
  printf 'HOME=%q exec %q' "$HOME" "$claude_bin"; printf ' %q' "${args[@]}"; echo ' "$@"'; } > "$work/bin/claude"
sh -n "$work/bin/claude" || { echo "the claude wrapper is not valid shell"; exit 1; }
chmod +x "$work/bin/claude"

frames=$work/frames-$name
rm -rf "$frames" && mkdir -p "$frames"
python3 -I "$here/demos.py" "$name" "$frames" "$site" > "$work/steps-$name.json"
browser=$(command -v playwright-mcp || true)
# The browser picture's site is served over http: Playwright's MCP server will not drive a file:// page.
if [ "$name" = browser ]; then
  (cd "$site" && exec python3 -I -m http.server 8765 --bind 127.0.0.1 > "$work/server.log" 2>&1) &
  server=$!
  trap 'kill "$server" 2>/dev/null' EXIT
fi
(cd "$site" && env -i HOME="$work/home" SHELL=/bin/bash PATH="$work/bin:${browser:+$(dirname "$browser"):}/usr/local/bin:/usr/bin:/bin" \
    LANG=en_US.UTF-8 TERM=xterm-256color XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-}" XDG_CACHE_HOME="$work/cache" \
    WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-}" DISPLAY="${DISPLAY:-}" XAUTHORITY="${XAUTHORITY:-}" XDG_CURRENT_DESKTOP="${XDG_CURRENT_DESKTOP:-}" \
    DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-}" \
    ECTO_SETTINGS_FILE="$work/settings.ini" HISTFILE=/dev/null QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
    ECTO_SCRIPT="$work/steps-$name.json" timeout 600 "$app" > "$work/app-$name.log" 2>&1) || true
# A run in which a wait ran out did not show what it was meant to (Claude Code not started, a turn not ended): no picture.
if grep -q "timed out waiting" "$work/app-$name.log"; then
  echo "FAILED: $name: $(grep -m1 "timed out waiting" "$work/app-$name.log")"; rm -f "$out"; exit 1
fi
[ "$name" = warm ] && exit 0
# Nothing the terminal showed may name this machine, its user or the real home folder (Claude may run ls -l, or
# print a path). The words come from the recording itself (frames.json), and the names from this machine.
python3 -I - "$frames/frames.json" "$(id -un)" "$(hostname -s)" "$HOME" <<'PY' || { rm -f "$out"; exit 1; }
import json, re, sys
frames, user, host, home = sys.argv[1], *sys.argv[2:]
shown = "\n".join(f.get("text", "") for f in json.load(open(frames)))
found = [w for w in (user, host) if re.search(r"(?<![\w.-])" + re.escape(w) + r"(?![\w-])", shown)]
found += [home] if home in shown else []
if found:
    sys.exit(f"FAILED: the recording's terminal shows {found!r}; no picture made")
PY
python3 -I "$here/make_gif.py" "$frames" "$out" 1200 "${SPEED:-1.3}"
