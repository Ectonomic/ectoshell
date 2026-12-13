#!/usr/bin/env bash
# Check: how long the Processes panel says a finished command took. A real bash started as the person's own shell runs
# `sleep 2`, `sleep 3` and `sleep 4` typed in the writing box, and the panel's own list is read. It fails unless each
# run's length (its end less its start) is the command's own, to within half a second: a run's start was read from the
# kernel's boot clock cut down to whole seconds and its end was the next time the list was looked at, so each read
# about a second long (a command of three seconds "Took 4 seconds"). Uses no Claude Code; the person's settings are not
# touched. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/process_duration/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
shell=$(command -v bash)
printf 'PS1="check\\$ "\n' > "$work/home/.bashrc"
(cd "$work/folder" && HOME="$work/home" HISTFILE= SHELL="$shell" LC_ALL=C.UTF-8 ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
try: f = json.loads((work / "processes.json").read_text())
except Exception as e: f = {}; failures.append(f"nothing was written ({e})")
rows = {r["command"]: r for r in f.get("finished") or []}
for seconds in (2, 3, 4):
    r = rows.get(f"sleep {seconds}")
    if r is None:
        failures.append(f"sleep {seconds} is not listed as finished, got {sorted(rows)}")
        continue
    took = r.get("tookMs")
    check(isinstance(took, (int, float)) and abs(took - seconds * 1000) <= 500, f"sleep {seconds} ran for {seconds * 1000} ms and the panel says {took} ms ({r.get('words')!r})")
log = [l for l in (work / "run.log").read_text().splitlines() if l.strip()]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a finished command's length in the Processes panel is the command's own, to within half a second")
PYEOF
