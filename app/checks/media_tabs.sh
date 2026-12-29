#!/usr/bin/env bash
# Check: the window keeps answering while a page plays sound and video in the Browser panel and tabs are opened and
# closed, in every way a person or a site opens one: a link opened behind the page with a middle press (and its tab
# closed by its mark), a target=_blank link and window.open from a press (each a tab in front, closed with Ctrl+W),
# Ctrl+T, a second media page left playing in a tab behind while tabs open and close, and that playing tab closed.
# The window is shown on a desktop of the check's own (kwin_wayland --virtual, in a session bus of its own); presses and
# keys go to the real window through the test driver. The app's test driver writes a heartbeat from the window's own
# thread every 200 milliseconds, and media_tabs/watch.py fails the check the moment the window has not answered for
# LIMIT seconds (2 by default), with the window thread's stack where gdb is there to read it.
# Sound goes nowhere: the app runs with a runtime folder of its own (no PipeWire or PulseAudio socket in it), no
# PulseAudio server, and ALSA given an empty configuration, so no device opens and the browser plays into nothing;
# the person's speakers and sound server are never reached. Pages are served from this machine; nothing is fetched
# from the network. "not run" where kwin_wayland, dbus-run-session or ffmpeg is missing. Needs the release build and
# python3. ROUNDS=<n> sets the rounds (60 by default), KEEP=<folder> keeps what the check saw.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
for tool in kwin_wayland dbus-run-session ffmpeg; do
  command -v "$tool" > /dev/null || { echo "ok: not run ($tool is needed)"; exit 0; }
done
# (The runtime folder holds the desktop's socket, whose path must stay short.)
work=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/ectoshell-check.XXXXXX")
server=""
cleanup() {
  [ -n "$server" ] && kill "$server" 2>/dev/null || true
  [ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.json "$work"/*.log "$KEEP"/ 2>/dev/null; } || true
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 143' TERM INT
mkdir -p "$work/served" "$work/home" "$work/run"
chmod 700 "$work/run"
cp "$here"/media_tabs/served/*.html "$work/served/"
# Six seconds of a moving picture and a tone, looped by the page.
ffmpeg -loglevel error -y -f lavfi -i testsrc2=size=640x360:rate=30 -f lavfi -i sine=frequency=440:sample_rate=48000 -t 6 \
  -c:v libvpx-vp9 -b:v 600k -c:a libopus -shortest "$work/served/clip.webm"
python3 -I "$here/browser_keys/serve.py" "$work/served" "$work/port" &
server=$!
for _ in $(seq 100); do [ -s "$work/port" ] && break; sleep 0.1; done
python3 -I "$here/media_tabs/steps.py" "$work" "${ROUNDS:-60}"
: > "$work/run/alsa.conf"
socket="ectoshell-check-$$"
cat > "$work/run.sh" <<RUN
cd "$work"
KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 kwin_wayland --virtual --width 1600 --height 1000 --socket $socket --no-lockscreen > "$work/kwin.log" 2>&1 &
compositor=\$!
for _ in \$(seq 100); do [ -e "\$XDG_RUNTIME_DIR/$socket" ] && break; sleep 0.1; done
sleep 1
env -u XDG_CONFIG_HOME -u XDG_DOWNLOAD_DIR WAYLAND_DISPLAY=$socket QT_QPA_PLATFORM=wayland DISPLAY= QT_FORCE_STDERR_LOGGING=1 \
  HOME="$work/home" HISTFILE=/dev/null ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini" \
  QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND, EXCLUDE 127.0.0.1"' \
  ECTO_BROWSER="http://127.0.0.1:$(cat "$work/port")/media.html" ECTO_SCRIPT="$work/steps.json" "$app" > "$work/app.log" 2>&1 &
shown=\$!
status=0
python3 -I "$here/media_tabs/watch.py" "$work/heartbeat.json" \$shown "${LIMIT:-2}" 400 "$work/stall.json" || status=\$?
wait \$shown 2>/dev/null || true
kill \$compositor; wait \$compositor 2>/dev/null || true  # (KWin writes its settings as it ends: the folder goes after.)
echo \$status > "$work/watched"
RUN
env XDG_RUNTIME_DIR="$work/run" PULSE_SERVER=unix:/nonexistent/pulse PIPEWIRE_REMOTE=nonexistent-pipewire \
  ALSA_CONFIG_PATH="$work/run/alsa.conf" dbus-run-session -- bash "$work/run.sh" > "$work/session.log" 2>&1 || true
python3 -I "$here/media_tabs/check.py" "$work" "$(cat "$work/watched" 2>/dev/null || echo 1)"
