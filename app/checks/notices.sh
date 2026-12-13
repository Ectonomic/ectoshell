#!/usr/bin/env bash
# Check: a shell that starts waiting while the window is not in front tells the desktop, and the notice's answer
# goes back to Claude Code. Nothing reaches the person's desktop: a stand-in for notify-send (checks/notices/notify)
# writes down what it is asked and answers when the check says. A stand-in posts Claude Code's own permission
# requests from inside the app's terminal; the window is never shown, so it is never the one in front. It fails
# unless: a yes or no sends one notice that stays, named for the shell, with what is asked and Allow, Deny and a
# way to the shell; Allow pressed on it goes back to Claude Code as allow; a command too long to read there
# carries no Allow or Deny; a notice whose request was answered in the window is taken back; and with notices
# switched off in the settings none is sent. Uses no Claude Code; the person's settings are not touched. Needs the
# release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/answers"
sed "s|POST|$here/claude_hooks/post_turn.py|g; s|OUT|$work|g" "$here/notices/steps.json" > "$work/steps.json"
(cd "$work" && NOTICE_LOG="$work/notices.log" NOTICE_ANSWERS="$work/answers" ECTO_NOTICE_PROGRAM="$here/notices/notify" ECTO_SETTINGS_FILE="$work/settings.ini" \
   QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
log = [json.loads(line) for line in (work / "notices.log").read_text().splitlines()] if (work / "notices.log").exists() else []
sent = [n for n in log if "sent" in n]
closed = [n["close"] for n in log if "close" in n]
check(len(sent) == 2, f"two requests with notices on send two notices, and the one with notices off sends none, got {len(sent)}: {[n.get('title') for n in sent]}")
first = sent[0] if sent else {}
check(first.get("title", "").endswith(" is waiting on you") and first.get("title", "") != " is waiting on you", f"the notice is named for the shell, got {first.get('title')!r}")
check(first.get("body") == "Bash command\ncargo test --release -p harbor --test renders", f"it says what is asked, got {first.get('body')!r}")
check(first.get("actions") == ["allow", "deny", "default", "show"] and first.get("stays") is True, f"it stays, with Allow, Deny and a way to the shell, got {first.get('actions')} stays {first.get('stays')}")
allowed = (work / "allowed.txt").read_text() if (work / "allowed.txt").exists() else ""
check('ANSWER {"behavior": "allow"' in allowed, f"Allow pressed on the notice goes back to Claude Code as allow, got {[l for l in allowed.splitlines() if 'ANSWER' in l]}")
second = sent[1] if len(sent) > 1 else {}
check(second.get("actions") == ["default", "show"] and "&quot;" not in second.get("body", "") and "sed -i" in second.get("body", ""), f"a command too long to read there carries no Allow or Deny, got {second.get('actions')}")
check(closed == [second.get("sent")], f"the notice whose request was answered in the window is taken back, and the one answered on the notice is not asked to close, got {closed} for {second.get('sent')}")
app_log = [x for x in (work / "app.log").read_text().splitlines() if x.strip()]
check(not app_log, "the app printed messages: " + " | ".join(app_log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a shell that starts waiting while the window is not in front sends a notice with its answers, Allow there goes back to Claude Code, a long command carries no yes or no, a notice answered in the window is taken back, and none is sent with notices off")
PYEOF
