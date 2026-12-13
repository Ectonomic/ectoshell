#!/usr/bin/env bash
# Check: how the Processes panel tells a finished command's end. A real bash started as the person's own shell, with its commands typed in the
# writing box: one that succeeds, one that fails (`timeout` ends it with status 124), one ended with Ctrl C and one ended
# by a real press on the panel's Stop button. It fails unless each row says so in words and in its mark: the one that
# succeeded wears the check, the one that failed the red cross and "Failed (exit 124)", the one ended with Ctrl C
# "Interrupted" and a stop mark, and the one the panel's Stop ended "Stopped" and a stop mark; and none of the three that
# did not succeed wears the success check. Uses no Claude Code; the person's settings are not touched. Needs the release build and
# python3. Set KEEP=<folder> to keep the window's picture.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/process_states/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
# The shell the way the app starts the person's own (so its commands are blocks, which is where a command's status comes from).
shell=$(command -v bash)
printf 'PS1="check\\$ "\n' > "$work/home/.bashrc"
(cd "$work/folder" && HOME="$work/home" SHELL="$shell" LC_ALL=C.UTF-8 ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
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
def row(command):
    r = rows.get(command)
    if r is None: failures.append(f"{command!r} is not listed as finished, got {sorted(rows)}")
    return r or {}
ok = row("sleep 1.6")
check(ok.get("state") == "done" and ok.get("icon") == "check", f"a command that succeeded wears the check, got {ok}")
bad = row("timeout 1.6 sleep 5")
check(bad.get("state") == "failed" and bad.get("icon") == "x" and bad.get("word") == "Failed (exit 124)" and str(bad.get("words")).startswith("Failed (exit 124)"), f"a command that failed shows as failed with its status in words, got {bad}")
c = row("sleep 30")
check(c.get("state") == "stopped" and c.get("icon") == "square" and c.get("word") == "Interrupted" and str(c.get("words")).startswith("Interrupted"), f"a command ended with Ctrl C shows as interrupted, got {c}")
s = row("sleep 31")
check(s.get("state") == "stopped" and s.get("icon") == "square" and s.get("word") == "Stopped" and str(s.get("words")).startswith("Stopped"), f"a command ended by the panel's Stop shows as stopped, got {s}")
check(all(r.get("icon") != "check" for r in (bad, c, s)), "none of the three that did not succeed wears the success check")
log = [l for l in (work / "run.log").read_text().splitlines() if l.strip()]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a finished command wears the check only if it succeeded; a failed one shows its status, one ended by Ctrl C or by Stop shows as stopped, each in words and in its mark")
PYEOF
