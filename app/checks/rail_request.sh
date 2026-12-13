#!/usr/bin/env bash
# Check: a yes or no Claude Code waits on is asked on the shell's row in the rail while another shell is in front,
# and answered there. A stand-in posts Claude Code's own permission request from inside the app's terminal. It
# fails unless: the row of the shell showing does not ask (its writing box does); with another shell in front the
# row carries what is asked, with Allow and Deny; a real press on Allow goes back to Claude Code as allow and the
# row stops asking; and a command too long to read on the row offers to review it in the shell, which a press
# shows, as is one shorter than that whose end the row's three lines cut off. Shows no window and uses no Claude Code. Needs the release build and python3. Set KEEP=<folder> to keep
# the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
sed "s|POST|$here/claude_hooks/post_turn.py|g; s|OUT|$work|g" "$here/rail_request/steps.json" > "$work/steps.json"
(cd "$work" && ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def first(name): return (facts(name).get("shells") or [{}])[0]
s = first("shown")
check(s.get("status") == "waiting" and s.get("asks") is None, f"the row of the shell in front does not ask, got status {s.get('status')} asks {s.get('asks')}")
o = first("other")
check(facts("other").get("rows") == 2 and facts("other").get("at") == 1, f"a second shell is in front, got {facts('other').get('rows')} rows at {facts('other').get('at')}")
check(o.get("asks") == {"who": "Bash command", "what": "cargo test --release -p harbor --test renders"} and o.get("asksLong") is False,
      f"the waiting shell's row carries what is asked, with its answers, got {o.get('asks')} long {o.get('asksLong')}")
a = first("allowed")
answer = (work / "answer.txt").read_text() if (work / "answer.txt").exists() else ""
check('ANSWER {"behavior": "allow"' in answer, f"a press on Allow goes back to Claude Code as allow, got {[l for l in answer.splitlines() if 'ANSWER' in l]}")
check(a.get("asks") is None and a.get("status") != "waiting" and facts("allowed").get("at") == 1, f"the row stops asking and the shell in front stays in front, got asks {a.get('asks')} status {a.get('status')} at {facts('allowed').get('at')}")
l = first("long")
check(l.get("asks") is not None and l.get("asksLong") is True, f"a command too long to read on the row is to be reviewed in the shell, got long {l.get('asksLong')}")
check(facts("reviewed").get("at") == 0, f"and a press on Review shows that shell, got {facts('reviewed').get('at')}")
m = first("mid")
check(m.get("asks") is not None and len(m["asks"].get("what", "")) < 160 and m.get("asksLong") is True,
      f"a command under 160 characters that the row's three lines cut short is to be reviewed in the shell too, never allowed unseen, got long {m.get('asksLong')} asks {m.get('asks')}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a waiting request is asked on its shell's row while another shell is in front, Allow there goes back to Claude Code, and one too long to read is reviewed in its shell")
PYEOF
