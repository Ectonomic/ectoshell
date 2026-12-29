#!/usr/bin/env bash
# Check: the desktop is told that an Ectoshell window wants the person (KWin's `demandsAttention`, which lights the window's entry
# in a taskbar). It runs on a desktop of the check's own (kwin_wayland --virtual, in a session bus of its own), so nothing
# appears on the person's; there are two virtual desktops on it, with Ectoshell on the first and a window of another program on
# the second, and what is marked is read from KWin itself. A stand-in for Claude Code posts events from inside the
# app's terminal, with the settings' notices switched off (they are about the pop-ups). It fails unless:
#   - with the other window in front, nothing is marked while Claude works, and the Ectoshell window is marked once Claude asks for
#     permission, finishes a turn, and fails one;
#   - each time the other window stays the active one and its desktop the one showing;
#   - and the same holds right after a link was opened from the Ectoshell window, when KWin would let the window come forward;
#   - the mark goes out when the person goes to the Ectoshell window, and the same events mark nothing while that window is active.
# "not run" where kwin_wayland, dbus-run-session or gdbus is missing. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
for program in kwin_wayland dbus-run-session gdbus; do
  command -v $program > /dev/null || { echo "ok: not run ($program is needed for a desktop of the check's own)"; exit 0; }
done
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/folder" "$work/config"
printf '[Rail]\nnotices=false\n' > "$work/settings.ini"
sed "s|STANDIN OUT|$here/attention/standin.py OUT|; s|OUT|$work|g" "$here/attention/steps.json" > "$work/steps.json"
# (What opens a link outside a browser's own window, stood in for: it keeps the permission it was handed and opens nothing.)
mkdir "$work/bin"
printf '#!/bin/sh\nprintf "%%s" "$XDG_ACTIVATION_TOKEN" > "%s"\n' "$work/opened" > "$work/bin/xdg-open"
chmod +x "$work/bin/xdg-open"
socket="ectoshell-check-$$"
# (The permission is for the check's keyboard, which KWin gives to no program by itself.)
cat > "$work/run.sh" <<RUN
export XDG_CONFIG_HOME="$work/config" HOME="$work/home"
KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 QT_FORCE_STDERR_LOGGING=1 QT_LOGGING_RULES="kwin_scripting.debug=true;js.debug=true;qml.debug=true" \
  kwin_wayland --virtual --width 1920 --height 1080 --socket $socket --no-lockscreen > "$work/kwin.log" 2>&1 &
compositor=\$!
for _ in \$(seq 100); do [ -S "\$XDG_RUNTIME_DIR/$socket" ] && break; sleep 0.1; done
sleep 1
WAYLAND_DISPLAY=$socket timeout 120 python3 -I "$here/attention/drive.py" "$here/attention" "$work" "$app"
kill \$compositor; wait \$compositor 2>/dev/null || true  # (KWin writes its settings as it ends: the folder goes after.)
RUN
dbus-run-session -- bash "$work/run.sh" > "$work/session.log" 2>&1 || true
[ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.log "$work"/*.json "$KEEP"/; } || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
try: readings = json.loads((work / "readings.json").read_text())
except Exception as e: sys.exit(f"FAILED: the check's own desktop gave no readings ({e}): " + (work / "session.log").read_text()[-600:])
if "link" not in readings:
    failures.append("the drive did not come to its end: " + (work / "session.log").read_text()[-600:] + (work / "window.log").read_text()[-300:])
def at(name): return readings.get(name) or {}
check(sorted(at("open").get("windows", [])) == ["ectoshell", "other"], f"(both windows are there, got {at('open')})")
def away(name, asking, what):
    s = at(name)
    check(s.get("asking") == asking, f"{what}, got {s.get('asking')}")
    check(s.get("active") == "other" and s.get("desktop") == 1, f"{name}: the other window must stay the active one, on its desktop, got {s.get('active')!r} on desktop {s.get('desktop')}")
def there(name, what):
    s = at(name)
    check(s.get("active") == "ectoshell" and s.get("desktop") == 0 and s.get("asking") == [], f"{what}, got {s}")
away("rest", [], "nothing is marked while Claude works")
away("asked", ["ectoshell"], "the window is marked when Claude asks for permission")
there("went-after", "the mark goes out when the person goes to the window")
there("asked-there", "a request marks nothing while the window is the active one")
there("done-there", "nor does the end of a turn")
for word, what in (("done", "finishes its turn"), ("failed", "fails its turn")):
    away(f"{word}-before", [], f"nothing is marked before Claude {what}")
    away(word, ["ectoshell"], f"the window is marked when Claude {what}")
    there(f"{word}-went", "and the mark goes out when the person goes to the window")
check(readings.get("permission", "").startswith("kwin-"), f"(the link must leave KWin with a permission, got {readings.get('permission')!r})")
away("link", ["ectoshell"], "the window is marked, and not raised, when Claude finishes after a link was opened from the window")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: KWin marks the Ectoshell window when Claude asks, finishes or fails while another window is in front, which keeps the keyboard and its desktop; the mark goes out when the person comes, and never shows at the active window")
PYEOF
