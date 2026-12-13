#!/usr/bin/env bash
# Check: the faded writing box while a command runs. A real bash runs `sleep 317`, and words are left in the box that
# were not sent. It fails unless the box then shows the running command alone, with the unsent words kept but not drawn
# beside it (they once read as part of the command: `sleep 317 z`), and unless they are drawn again, as they were left,
# when Ctrl C ends the command and the box is live again. Uses no Claude Code; the person's settings are not touched.
# Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  for pid in $(pgrep -u "$(id -u)" -x sleep || true); do
    [ "$(tr '\0' ' ' < /proc/$pid/cmdline 2>/dev/null)" = "sleep 317 " ] && kill "$pid" 2>/dev/null || true
  done
  rm -rf "$work"
}
trap cleanup EXIT
sed "s|OUT|$work|g" "$here/running_box/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 60 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
r, b = facts("running"), facts("back")
check(r.get("shows") is False and str(r.get("prefix", "")).endswith("sleep 317"), f"while the command runs the faded box carries the running command, got live {r.get('shows')} and {r.get('prefix')!r}")
check(r.get("text") == "zdraft", f"the unsent words are kept in the box, got {r.get('text')!r}")
check(r.get("draftShown") is False, "but they are not drawn beside the running command")
check(b.get("shows") is True and b.get("text") == "zdraft" and b.get("draftShown") is True, f"after the command ends the words are back, drawn, got live {b.get('shows')} text {b.get('text')!r} drawn {b.get('draftShown')}")
log = [l for l in (work / "run.log").read_text().splitlines() if l.strip()]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: while a command runs the faded box shows the running command alone, and the words that were not sent come back when it ends")
PYEOF
