#!/usr/bin/env bash
# Check: the folders Ectoshell keeps in the runtime folder (`$XDG_RUNTIME_DIR/ectoshell-<pid>`, in memory) do not pile up. Run
# on a desktop of the check's own (kwin_wayland --virtual, in a session bus of its own) with a runtime folder of the check's own,
# so neither the person's desktop nor the person's runtime folder is touched. Before the Ectoshell that is looked at starts:
# folders left for a number no process has, for a process that has ended, and for a running process that is not an
# Ectoshell; one left by an Ectoshell killed outright; one of a running Ectoshell whose program file was deleted while it
# ran (as an update does); and one whose name is not a number. It fails unless the Ectoshell that starts removes the first
# four and keeps the running Ectoshell's and the one not named for a process; an Ectoshell that ends normally removes its own;
# and nothing else in the runtime folder is touched. "not run" where kwin_wayland or dbus-run-session is missing. Needs the
# release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
if ! command -v kwin_wayland > /dev/null || ! command -v dbus-run-session > /dev/null; then
  echo "ok: not run (kwin_wayland and dbus-run-session are needed for a desktop of the check's own)"; exit 0
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/run" "$work/copy"
chmod 700 "$work/run"
for name in replaced killed looked; do sed "s|OUT|$work|g; s|NAME|$name|g" "$here/runtime_folders/steps.json" > "$work/$name.json"; done
cp "$app" "$work/copy/ectoshell"
[ -x "$here/../target/release/ectoshell-statusline" ] && cp "$here/../target/release/ectoshell-statusline" "$work/copy/"
cat > "$work/run.sh" <<RUN
set -u
run="$work/run"
export XDG_RUNTIME_DIR="\$run"
kwin_wayland --virtual --width 1600 --height 1000 --socket ectoshell-check --no-lockscreen > "$work/kwin.log" 2>&1 &
compositor=\$!
for _ in \$(seq 100); do [ -e "\$run/ectoshell-check" ] && break; sleep 0.1; done
sleep 1
export WAYLAND_DISPLAY=ectoshell-check QT_QPA_PLATFORM=wayland DISPLAY= QT_FORCE_STDERR_LOGGING=1 HOME="$work/home" HISTFILE= \
  ECTO_PROGRAM="bash --norc --noprofile" ECTO_SETTINGS_FILE="$work/settings.ini"
started() { for _ in \$(seq 150); do [ -d "\$run/ectoshell-\$1" ] && return 0; sleep 0.1; done; echo "no folder for \$1"; }
# A running Ectoshell whose program file is deleted while it runs.
ECTO_SCRIPT="$work/replaced.json" "$work/copy/ectoshell" > "$work/replaced.log" 2>&1 & replaced=\$!
started \$replaced; sleep 1; rm "$work/copy/ectoshell"
# An Ectoshell killed outright.
ECTO_SCRIPT="$work/killed.json" "$app" > "$work/killed.log" 2>&1 & killed=\$!
started \$killed; sleep 1; kill -KILL \$killed; wait \$killed 2>/dev/null
# The other leftovers (made after those two Ectoshells started, which would have removed them).
sleep 300 & other=\$!
true & gone=\$!; wait \$gone
mkdir -p "\$run/ectoshell-99999999/shell" "\$run/ectoshell-\$gone/shell" "\$run/ectoshell-\$other/shell" "\$run/ectoshell-notes/shell"
echo "\$gone \$other \$replaced \$killed" > "$work/pids.txt"
ls "\$run" > "$work/before.txt"
# The Ectoshell looked at: what is left while it runs, and after it ends.
ECTO_SCRIPT="$work/looked.json" "$app" > "$work/app.log" 2>&1 & looked=\$!
started \$looked; sleep 2
echo "\$looked" >> "$work/pids.txt"
ls "\$run" > "$work/during.txt"
touch "$work/go-looked"; wait \$looked
ls "\$run" > "$work/after.txt"
touch "$work/go-replaced"; wait \$replaced
ls "\$run" > "$work/last.txt"
kill \$other; kill \$compositor; wait \$compositor 2>/dev/null || true  # (KWin writes its settings as it ends.)
RUN
dbus-run-session -- timeout 150 bash "$work/run.sh" > "$work/session.log" 2>&1 || true
python3 -I - "$work" <<'PYEOF'
import pathlib, sys
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def listed(name):
    p = work / f"{name}.txt"
    if not p.exists(): failures.append(f"{name}: the runtime folder was not listed"); return set()
    return set(p.read_text().split())
pids = (work / "pids.txt").read_text().split() if (work / "pids.txt").exists() else []
if len(pids) != 5:
    print("FAILED\n - the Ectoshells did not all start: " + " | ".join((work / "session.log").read_text().splitlines()[-4:])); sys.exit(1)
gone, other, replaced, killed, looked = pids
before, during, after, last = listed("before"), listed("during"), listed("after"), listed("last")
planted = {f"ectoshell-{n}" for n in ("99999999", gone, other, killed)}
check(planted <= before and f"ectoshell-{replaced}" in before, f"the leftovers are there before the Ectoshell looked at starts, got {sorted(before)}")
check(not (planted & during), f"an Ectoshell that starts removes the folders of processes that are gone or are not Ectoshells, left {sorted(planted & during)}")
check(f"ectoshell-{replaced}" in during, "an Ectoshell that starts keeps the folder of a running Ectoshell, even one whose program file was replaced")
check("ectoshell-notes" in during and "ectoshell-check" in during, f"an Ectoshell that starts touches nothing not named for a process, got {sorted(during)}")
check(f"ectoshell-{looked}" in during and f"ectoshell-{looked}" not in after, "an Ectoshell that ends normally removes its own folder")
check(f"ectoshell-{replaced}" not in last, "an Ectoshell whose program file was replaced removes its own folder when it ends")
# (The check's runtime folder has no sound server in it, which Qt's sound says; nothing else may be said.)
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip() and "pipewire" not in x and "PulseAudioService" not in x]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: an Ectoshell that starts removes what Ectoshells that were killed, and numbers reused by other programs, left in the runtime folder, keeps a running Ectoshell's folder (its program file replaced or not), and an Ectoshell that ends removes its own")
PYEOF
