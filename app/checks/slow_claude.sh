#!/usr/bin/env bash
# Check: a message reaches a Claude Code that is slow to keep up exactly as written. The writing box types a draft into Claude
# Code's own line as the person writes, and reads the line back off the screen; a stand-in that takes a few keys at a time and
# then stands still shows a line that is behind what was typed. It fails unless each message sent (one after a pause,
# one at once, one rewritten halfway) arrives once, whole, with nothing left of an earlier draft in front. The window is hidden.
# Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  for pid in $(pgrep -u "$(id -u)" -f "$here/slow_claude/claude" || true); do
    [ "$(readlink "/proc/$pid/cwd" 2>/dev/null)" = "$work/folder" ] && kill "$pid" 2>/dev/null || true
  done
  rm -rf "$work"
}
trap cleanup EXIT
mkdir -p "$work/home" "$work/folder"
first="please read the notes in this folder and say what is missing, number $RANDOM"
second="now write the missing part as a short list, number $RANDOM"
third="a draft that is thrown away before the end"
fourth="tell me which of the notes is the oldest one, number $RANDOM"
sed "s|STANDIN|$here/slow_claude/claude|; s|FIRST|$first|; s|SECOND|$second|; s|THIRD|$third|; s|FOURTH|$fourth|" "$here/slow_claude/steps.json" > "$work/steps.json"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" "$first" "$second" "$fourth" <<'PYEOF'
import pathlib, sys
work, wanted = pathlib.Path(sys.argv[1]), sys.argv[2:]
got = (work / "folder/got").read_text().splitlines() if (work / "folder/got").exists() else []
failures = [] if got == wanted else [f"each message arrives once and whole: sent {wanted}, arrived {got}"]
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip()]
if log: failures.append("the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: three messages reach a Claude Code that is slow to keep up once each and exactly as written")
PYEOF
