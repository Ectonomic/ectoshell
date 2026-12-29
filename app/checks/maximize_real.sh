#!/usr/bin/env bash
# Check: a real window made maximized and put back, twice, on a desktop of the check's own. The window is shown, but
# only inside a compositor started here with no screen (kwin_wayland --virtual, in a session bus of its own), so
# nothing appears on the person's desktop; the compositor is stopped at the end. It fails unless: maximized, the
# window is as wide as that desktop's screen, and the terminal and the column have each kept their share of the
# width (the terminal is not left at its windowed width beside a column grown to the rest); put back, the window,
# the terminal and the column are exactly as wide as before; and the second round gives the same as the first.
# "not run" where kwin_wayland or dbus-run-session is missing. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
if ! command -v kwin_wayland > /dev/null || ! command -v dbus-run-session > /dev/null; then
  echo "ok: not run (kwin_wayland and dbus-run-session are needed for a desktop of the check's own)"; exit 0
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/folder"
sed "s|OUT|$work|g" "$here/maximize_real/steps.json" > "$work/steps.json"
socket="ectoshell-check-$$"
cat > "$work/run.sh" <<RUN
kwin_wayland --virtual --width 2560 --height 1440 --socket $socket --no-lockscreen > "$work/kwin.log" 2>&1 &
compositor=\$!
python3 -I -c 'import os, sys, time
path = os.path.join(os.environ["XDG_RUNTIME_DIR"], sys.argv[1])
for _ in range(100):
    if os.path.exists(path): break
    time.sleep(0.1)
time.sleep(1)' $socket
(cd "$work/folder" && HOME="$work/home" HISTFILE= WAYLAND_DISPLAY=$socket QT_QPA_PLATFORM=wayland DISPLAY= ECTO_PROGRAM="bash --norc --noprofile" \
   ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_SCRIPT="$work/steps.json" timeout 60 "$app" > "$work/app.log" 2>&1) || true
kill \$compositor; wait \$compositor 2>/dev/null || true  # (KWin writes its settings as it ends: the folder goes after.)
RUN
dbus-run-session -- bash "$work/run.sh" > "$work/session.log" 2>&1 || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
b, m, a, m2, a2 = (facts(n) for n in ("before", "max", "after", "max2", "after2"))
if not failures:
    share = b["columnWidth"] / b["viewWidth"]
    for name, big in (("the first time", m), ("the second time", m2)):
        if big["visibility"] != 4 or big["windowWidth"] != 2560: failures.append(f"{name} the window must be maximized on the 2560 wide screen, got state {big['visibility']} and {big['windowWidth']} wide")
        if abs(big["columnWidth"] / big["viewWidth"] - share) > 0.01: failures.append(f"maximized {name}, the column must keep its share of the width ({share:.3f}), got {big['columnWidth']} of {big['viewWidth']}")
        if big["termWidth"] <= b["termWidth"]: failures.append(f"maximized {name}, the terminal must grow with the window, was {b['termWidth']} and is {big['termWidth']}")
    for name, back in (("the first time", a), ("the second time", a2)):
        for k in ("windowWidth", "columnWidth", "termWidth", "wanted"):
            if back[k] != b[k]: failures.append(f"put back {name}, {k} must be as before: was {b[k]}, is {back[k]}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip()]
if log: failures.append("the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a real window maximized and put back, twice, keeps the terminal's and the column's shares while large and comes back exactly as it was")
PYEOF
