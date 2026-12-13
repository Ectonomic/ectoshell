#!/usr/bin/env bash
# Check: shortcut protection, the settings' tick that keeps everyday editing shortcuts from stopping a program. A
# real shell runs in a window that is never shown. It fails unless, with the tick on: Ctrl+C
# in the writing box with a draft and nothing selected keeps the draft, sends the shell nothing and says at the
# box's foot that a second press interrupts; the warning goes by itself after two seconds; a second press within
# them reaches the shell; Ctrl+D pressed once with nothing written does not end the shell; with a command running
# and words selected in the terminal, Ctrl+C copies the words, lets the selection go and leaves the command
# running, and the next Ctrl+C stops it. And unless, with nothing set (the tick is off at first), Ctrl+C lets a draft go as in any terminal.
# What is copied is kept from the desktop's clipboard. Uses no Claude Code; the person's settings are not
# touched. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/folder"
run() {
  mkdir -p "$work/$1"
  sed "s|OUT|$work/$1|g" "$here/shortcut_guard/$1.json" > "$work/$1.steps.json"
  (cd "$work/folder" && HOME="$work/home" HISTFILE= LC_ALL=C.UTF-8 ECTO_SETTINGS_FILE="$work/$1.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
     ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/$1.steps.json" timeout 90 "$app" > "$work/$1.log" 2>&1) || true
}
# With the tick on, and then with nothing set: the protection is off until the person ticks it.
printf '[Rail]\nguard=true\n' > "$work/on.ini"
run on
run off
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(run, name):
    try: return json.loads((work / run / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{run}/{name}: nothing was written ({e})"); return {}
def words(run, name):
    try: return (work / run / f"{name}.txt").read_text()
    except Exception as e: failures.append(f"{run}/{name}: nothing was written ({e})"); return ""
once = facts("on", "once")
check(once.get("text") == "echo keep" and str(once.get("guardHint", "")).startswith("Press Ctrl C again") and "^C" not in words("on", "once"),
      f"Ctrl+C once keeps the draft, sends the shell nothing and says a second press interrupts, got text {once.get('text')!r}, foot {once.get('guardHint')!r}")
check(facts("on", "expired").get("guardHint") == "", f"the warning goes by itself, got {facts('on', 'expired').get('guardHint')!r}")
check("^C" in words("on", "twice") and facts("on", "twice").get("guardHint") == "", f"a second press within two seconds reaches the shell, got the screen {words('on', 'twice').strip().splitlines()[-2:]}")
end = facts("on", "end-once")
# (That the shell is still there is seen by what follows: a command runs in it.)
check(str(end.get("guardHint", "")).startswith("Press Ctrl D again to end") and end.get("shows") is True,
      f"Ctrl+D once with nothing written says a second press ends the shell, and ends nothing, got foot {end.get('guardHint')!r} with the box showing: {end.get('shows')}")
check(facts("on", "running").get("running") == 1, f"a command is left running in the terminal, got {facts('on', 'running')}")
selected = words("on", "selected")
copied = facts("on", "copied")
check(selected.strip() != "" and copied.get("copied") == selected and words("on", "after-copy") == "",
      f"with words selected in the terminal, Ctrl+C copies them and lets the selection go, got selected {selected!r}, copied {copied.get('copied')!r}, selected after {words('on', 'after-copy')!r}")
check(facts("on", "still-running").get("running") == 1, f"and the command is left running, got {facts('on', 'still-running')}")
check(facts("on", "stopped").get("running") == 0, f"the next Ctrl+C, with nothing selected, stops the command, got {facts('on', 'stopped')}")
off = facts("off", "off")
check(off.get("text") == "" and off.get("guardHint") == "", f"with the tick off Ctrl+C lets a draft go as it used to, got text {off.get('text')!r}, foot {off.get('guardHint')!r}")
for run in ("on", "off"):
    log = [x for x in (work / f"{run}.log").read_text().splitlines() if x.strip()]
    check(not log, f"the run with the tick {run} printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: with shortcut protection on, Ctrl+C keeps a draft and reaches the shell only at a second press, Ctrl+D once ends nothing, and Ctrl+C on selected words copies them and leaves a running command alone; with it off the keys act as before")
PYEOF
