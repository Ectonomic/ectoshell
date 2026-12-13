#!/usr/bin/env bash
# Check: the menu of the rail's plus. It fails unless: the plus opens a menu that offers a new shell and a new
# Claude Code session, with Claude Code's modes, its two ways of taking up an old session and its Remote Control
# as ticks, none on at first; a tick stays in the open menu, and a second tick in its group takes the first one's place; "New Claude
# Code session" starts a new shell and runs Claude Code in it with what is ticked (a stand-in named claude writes
# down what it was started with); "New shell" starts a plain shell; and what is ticked is kept in the settings
# for the next time. Uses no Claude Code; the settings are a file of the check's own. Needs the release build and
# python3. Set KEEP=<folder> to keep the window's picture.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  for pid in $(pgrep -u "$(id -u)" -f "$work/bin/claude" || true); do kill "$pid" 2>/dev/null || true; done
  [ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT
mkdir -p "$work/home" "$work/folder" "$work/bin"
cp "$here/start_menu/claude" "$work/bin/claude"
sed "s|OUT|$work|g" "$here/start_menu/steps.json" > "$work/steps.json"
(cd "$work/folder" && HOME="$work/home" PATH="$work/bin:$PATH" SHELL="$(command -v bash)" START_MENU_HEARD="$work/heard.txt" ECTO_SETTINGS_FILE="$work/settings.ini" \
   QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
m = facts("menu")
names = [i.get("name") for i in m.get("items", [])]
check(m.get("open") is True and names == ["New shell", "New Claude Code session", "Skip permissions", "Auto mode", "Accept edits", "Plan mode", "Don't ask", "Resume an old session", "Continue the last session", "Remote Control"],
      f"the plus opens the menu of what to start, got open {m.get('open')} with {names}")
check(not any(i.get("tick") for i in m.get("items", [])) and m.get("command") == "claude", f"nothing is ticked at first, got {[i.get('name') for i in m.get('items', []) if i.get('tick')]} for {m.get('command')!r}")
check(m.get("popup") is True and m.get("height", 0) > 100 and all(abs(a - b) < 1 for a, b in zip(m.get("place", [0, 0]), m.get("asked", [9, 9]))), f"the menu is a pop-up window of its own with its whole height, where it was asked for, got {m.get('place')} and {m.get('height')} tall in {m.get('room')}")
# It hangs from the plus: the desktop is asked for the button's own rectangle, under its foot, to turn it over where there is no room.
hang, ask = m.get("hangs", [0, 0, 0, 0]), m.get("placement") or {}
check(hang[2] > 0 and hang[3] > 0 and abs(m.get("asked", [0, 0])[1] - (hang[1] + hang[3] + 4)) < 1.5 and all(abs(x - y) <= 1 for x, y in zip(ask.get("rect", [0, 0, 0, 0]), hang)) and ask.get("anchor") == 10 and ask.get("gravity") == 12,
      f"the menu hangs from the plus's button: its rectangle is asked of the desktop, anchored at its bottom left, with the menu under its foot, got {hang} and {ask} for {m.get('asked')}")
t = facts("ticked")
ticked = [i.get("name") for i in t.get("items", []) if i.get("tick")]
check(t.get("open") is True and ticked == ["Skip permissions", "Resume an old session", "Remote Control"],
      f"a tick stays in the open menu, and a second mode takes the first one's place, got open {t.get('open')} with {ticked}")
check(t.get("command") == "claude --dangerously-skip-permissions --resume --remote-control", f"what is ticked is what Claude Code is started with, got {t.get('command')!r}")
s = facts("started")
heard = (work / "heard.txt").read_text().splitlines() if (work / "heard.txt").exists() else []
check(s.get("open") is False and s.get("shells") == 2, f"New Claude Code session closes the menu and starts a shell, got open {s.get('open')} with {s.get('shells')} shells")
check(len(heard) == 1 and heard[0].endswith("--dangerously-skip-permissions --resume --remote-control"), f"and Claude Code is run in it with what was ticked, got {heard}")
sh = facts("shell")
check(sh.get("shells") == 3 and len(heard) == 1 and sh.get("old") == "" and sh.get("mode") == "skip", f"New shell starts a plain shell, and a tick taken off is off, got {sh.get('shells')} shells, {len(heard)} Claude Code runs, mode {sh.get('mode')!r} old {sh.get('old')!r}")
kept = (work / "settings.ini").read_text() if (work / "settings.ini").exists() else ""
check("claudeMode=skip" in kept and "claudeRemote=true" in kept, f"what is ticked is kept in the settings, got {kept!r}")
log = [x for x in (work / "run.log").read_text().splitlines() if x.strip()]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the plus offers a new shell and a new Claude Code session, Claude Code's modes are ticks that are kept, and a session is started with what is ticked")
PYEOF
