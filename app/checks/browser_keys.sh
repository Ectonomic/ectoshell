#!/usr/bin/env bash
# Check: the usual browser keys work while the keyboard is in the Browser panel, and every one of them still reaches the
# shell while the keyboard is in a shell. Real keys and a real pointer, pressed by KWin on a desktop of the check's own
# (kwin_wayland --virtual, in a session bus of its own; browser_keys/driver.py through KWin's EIS interface), with the
# window shown there. Two runs of the app:
#  - the Browser: Ctrl+W, Ctrl+F4, Ctrl+T, Ctrl+Shift+T, Ctrl+Tab, Ctrl+Shift+Tab, Ctrl+PgDown, Ctrl+PgUp, Ctrl+1 to Ctrl+9,
#    Ctrl+Shift+PgUp and Ctrl+Shift+PgDown for tabs; Ctrl+L, Alt+D and F6 to the address field, Ctrl+Enter and Alt+Enter
#    there; F5, Ctrl+R, Ctrl+Shift+R and Shift+F5 reload; Alt+Left and Alt+Right; Escape stops a page that loads; Ctrl+F,
#    the zoom keys, Ctrl+S, Ctrl+P, Ctrl+U, F11, F12; Space, Shift+Space, PgDown, Home and End scroll; Ctrl and a press,
#    a middle press, and Ctrl+Shift and a press on a link; a page that keeps keys of its own keeps those Chrome lets it
#    keep and never sees the tab keys Chrome keeps; Ctrl+Shift+P still opens the search;
#  - a shell: the same keys with the keyboard in the writing box, which must do there what they did before the Browser
#    had keys of its own, and with a program in the terminal, which must be sent the same bytes as before; Ctrl+Shift+T,
#    Ctrl+PgUp and Ctrl+PgDown still open and go between shells.
# The check's desktop leaves Ctrl+F4 to the app (KDE Plasma keeps it for its fourth desktop otherwise). Pages are served
# from this machine (browser_keys/serve.py); nothing is fetched from the network. "not run" where kwin_wayland,
# dbus-run-session, libei or python's dbus module is missing. Needs the release build and python3. KEEP=<folder> keeps
# what the check saw. PANEL_MODE=offscreen runs the Browser part alone with the page in the panel's own hidden scene
# (browser_keys_offscreen.sh).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
if ! command -v kwin_wayland > /dev/null || ! command -v dbus-run-session > /dev/null \
   || ! python3 -I -c 'import ctypes, dbus; ctypes.CDLL("libei.so.1")' 2> /dev/null; then
  echo "ok: not run (kwin_wayland, dbus-run-session, libei and python's dbus module are needed for real keys)"; exit 0
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
server=""
cleanup() {
  [ -n "$server" ] && kill "$server" 2>/dev/null || true
  [ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp -r "$work"/browser "$work"/shell "$KEEP"/ 2>/dev/null; } || true
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 143' TERM INT
mkdir -p "$work/served"
cp "$here"/browser_keys/*.html "$work/served/"
python3 -I "$here/browser_keys/serve.py" "$work/served" "$work/port" &
server=$!
for _ in $(seq 100); do [ -s "$work/port" ] && break; sleep 0.1; done

run() {
  local kind=$1 dir=$work/$1
  mkdir -p "$dir/home" "$dir/kwin-config"
  cp "$work/port" "$dir/port"
  printf '[kwin]\nSwitch to Desktop 4=none,Ctrl+F4,Switch to Desktop 4\n' > "$dir/kwin-config/kglobalshortcutsrc"
  python3 -I "$here/browser_keys/plan.py" "$kind" "$dir" "python3 -I $here/browser_keys/recorder.py"
  local socket="ectoshell-check-$$-$kind"
  # (Time for the run: four seconds an action, and a minute to start.)
  local seconds=$(( $(python3 -I -c 'import json, sys; print(len(json.load(open(sys.argv[1]))))' "$dir/plan.json") * 4 + 60 ))
  cat > "$dir/run.sh" <<RUN
XDG_CONFIG_HOME="$dir/kwin-config" KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 kwin_wayland --virtual --width 1600 --height 1000 --socket $socket --no-lockscreen > "$dir/kwin.log" 2>&1 &
compositor=\$!
python3 -I -c 'import os, sys, time
path = os.path.join(os.environ["XDG_RUNTIME_DIR"], sys.argv[1])
for _ in range(100):
    if os.path.exists(path): break
    time.sleep(0.1)
time.sleep(1)' $socket
export WAYLAND_DISPLAY=$socket QT_QPA_PLATFORM=wayland DISPLAY= QT_FORCE_STDERR_LOGGING=1
(cd "$dir" && env -u XDG_CONFIG_HOME -u XDG_DOWNLOAD_DIR HOME="$dir/home" HISTFILE=/dev/null ECTO_PROGRAM="bash --norc --noprofile" \
   ECTO_SETTINGS_FILE="$dir/settings.ini" QTWEBENGINE_CHROMIUM_FLAGS='--host-resolver-rules="MAP * ~NOTFOUND, EXCLUDE 127.0.0.1"' \
   ECTO_BROWSER="http://127.0.0.1:$(cat "$work/port")/keys.html" ECTO_SCRIPT="$dir/steps.json" timeout $((seconds + 5)) "$app" > "$dir/app.log" 2>&1) &
shown=\$!
timeout $seconds python3 -I "$here/browser_keys/driver.py" "$dir" "$dir/plan.json" > "$dir/driver.log" 2>&1 || true
wait \$shown || true
kill \$compositor; wait \$compositor 2>/dev/null || true  # (KWin writes its settings as it ends: the folder goes after.)
RUN
  dbus-run-session -- bash "$dir/run.sh" > "$dir/session.log" 2>&1 || true
}
run browser
[ -z "${PANEL_MODE:-}" ] && run shell
python3 -I "$here/browser_keys/check.py" "$work" ${PANEL_MODE:+browser}
