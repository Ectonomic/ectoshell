#!/usr/bin/env bash
# Check: a box (with its list) that a Claude Code which has ended left on the screen is not taken for the prompt of the next one. A stand-in
# (prompt_box/claude) ends in a shell, and the next one, started with --picker, draws Claude Code's list of sessions to resume
# (`claude --resume`) under the old box without clearing the screen, as the real one may. It fails unless, while that list shows,
# the writing box is not live, the terminal takes the keys and every row of the list is drawn; Enter reaches the stand-in and resumes
# it; and then the box is live at its prompt and a message arrives once, as written. Shows no window and uses no Claude Code.
# Needs the release build and python3. Set KEEP=<folder> to keep what the check saw.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  for pid in $(pgrep -u "$(id -u)" -f "$here/prompt_box/claude $work" || true); do kill "$pid" 2>/dev/null || true; done
  [ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.png "$work"/*.json "$work"/*.txt "$KEEP"/ 2>/dev/null; } || true
  rm -rf "$work"
}
trap cleanup EXIT
message="carry on from here, number $RANDOM"
sed "s|STANDIN|$here/prompt_box/claude|g; s|OUT|$work|g; s|MESSAGE|$message|" "$here/claude_resume/steps.json" > "$work/steps.json"
mkdir "$work/home"
(cd "$work" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" "$message" <<'PYEOF'
import json, pathlib, sys
work, message = pathlib.Path(sys.argv[1]), sys.argv[2]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
first = facts("first")
check(first.get("shows") is True and (first.get("tailRow") or -1) >= 0, f"the first stand-in's box is found while it runs, got {first.get('shows')} row {first.get('tailRow')}")
p = facts("picker")
check(p.get("shows") is False and p.get("termKeys") is True and p.get("dim", 1) < 1,
      f"while the list of sessions shows, the writing box is not live and the terminal takes the keys, got {[p.get(k) for k in ('shows', 'typing', 'termKeys', 'dim')]}")
screen = (work / "picker.txt").read_text().split("\n") if (work / "picker.txt").exists() else []
listed = [y for y, row in enumerate(screen) if "Resume session" in row or "first session words" in row or "enter to resume" in row]
painted = p.get("painted") or []
check(len(listed) == 3 and all(y < len(painted) and painted[y] >= 0 for y in listed), f"every row of the list is drawn, got rows {listed} painted {[painted[y] if y < len(painted) else None for y in listed]}")
first_heard = (work / "first.txt").read_text().splitlines() if (work / "first.txt").exists() else []
check(first_heard == ["RAN /exit"], f"the first stand-in ends on /exit taken from its list, got {first_heard}")
heard = (work / "heard.txt").read_text().splitlines() if (work / "heard.txt").exists() else []
check(heard == ["RESUMED", message], f"Enter resumes the session and the message arrives once, as written, got {heard}")
r = facts("resumed")
check(r.get("shows") is True and r.get("typing") is True, f"once resumed, the box is live at the prompt, got {[r.get(k) for k in ('shows', 'typing', 'termKeys', 'dim')]}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a box left by a Claude Code that has ended is not taken for the next one's prompt, its list of sessions is drawn and takes the keys, and the box is live once the session is resumed")
PYEOF
