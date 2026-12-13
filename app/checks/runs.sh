#!/usr/bin/env bash
# Check: the commands a session runs reach the Processes panel, named by Claude's own words, and Stop ends one.
# Inside the app's own terminal a stand-in for Claude Code (checks/runs/claude) starts a command the way the real
# one does, beside a command of the shell's own. Shows no window and uses no Claude Code. Needs the release build
# and python3. Set KEEP=<folder> to keep the window's picture.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  # End what the stand-in left running: only processes whose own command line names this check's folder or
  # the stand-in's two sleeps, and that this user owns.
  for pid in $(pgrep -u "$(id -u)" -f "sleep 30[456]$" || true) $(pgrep -u "$(id -u)" -f "$here/runs/claude" || true); do
    kill "$pid" 2>/dev/null || true
  done
  [ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT
sed "s|STANDIN|$here/runs/claude|g; s|OUT|$work|g" "$here/runs/steps.json" > "$work/steps.json"
(cd "$work" && QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PY'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def runs(name):
    path = work / (name + ".json")
    return json.loads(path.read_text()) if path.exists() else []
again = [r for r in runs("again") if r["command"] == "sleep 1.3"]
check(len(again) == 2 and all(r["endedMs"] != 0 for r in again), f"Run again at the shell's prompt runs the command once more, got {[(r['command'], r['endedMs'] != 0) for r in runs('again')]}")
running = [r for r in runs("running") if r["command"] != "sleep 1.3"]
check(len(running) == 2, f"two runs must show (the shell's own and Claude's), got {[r.get('command') for r in running]}")
own = [r for r in running if not r["byClaude"]]
claudes = [r for r in running if r["byClaude"]]
check(len(own) == 1 and own[0]["command"] == "sleep 304", "the shell's own command must show as its command line")
if claudes:
    c = claudes[0]
    check(c["command"].startswith("echo 'wrote reel-1.png'") and "eval" not in c["command"], f"Claude's run must be named by Claude's own command, got {c['command']!r}")
    check(c["what"] == "Shoot the reel at 558 wide", f"Claude's words for the command must show, got {c['what']!r}")
    check(c["tail"] == ["wrote reel-1.png", "wrote reel-2.png"], f"the last lines of its output must show, got {c['tail']!r}")
    check(c["under"] == ["sleep"], f"the program under it must show, got {c['under']!r}")
    check(c["endedMs"] == 0, "it must show as running")
else:
    check(False, "Claude's run did not show")
stopped = {r["command"]: r for r in runs("stopped")}
ended = [r for r in stopped.values() if r["byClaude"] and r["endedMs"] != 0]
check(len(ended) == 1, "after Stop, Claude's run must show as finished")
check(stopped.get("sleep 304", {}).get("endedMs") == 0, "the shell's own command must still be running")
try: states = json.loads((work / "process-facts.json").read_text()).get("finished") or []
except Exception as e: states = []; failures.append(f"no process facts ({e})")
claude_row = [r for r in states if r["command"].startswith("echo 'wrote reel-1.png'")]
check(len(claude_row) == 1 and claude_row[0]["state"] == "stopped" and claude_row[0]["word"] == "Stopped" and claude_row[0]["icon"] != "check",
      f"a run of Claude's that the panel's Stop ended, whose status is not known, shows as stopped and not with the success check, got {claude_row}")
check(all(r["icon"] != "check" or r["code"] == 0 for r in states), f"no finished run wears the success check unless its status is known to be 0, got {[(r['command'], r['code'], r['icon']) for r in states]}")
placed = (work / "again.txt").read_text() if (work / "again.txt").exists() else ""
check(placed.startswith("! echo 'wrote reel-1.png'"), f"with Claude Code in front, Run again sets the command in the writing box as a shell line and does not send it, got {placed!r}")
log = [l for l in (work / "app.log").read_text().splitlines() if l.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the shell's command and Claude's command show in the Processes panel, Claude's by its own words, Stop ends one, and Run again runs one at the shell's prompt")
PY
