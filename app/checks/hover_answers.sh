#!/usr/bin/env bash
# Check: the shell's hover card answers what Claude Code waits on, as the mock draws it. A stand-in posts Claude Code's
# own permission requests from inside the app's terminal while another shell is in front. It fails unless: the card
# of the waiting shell carries what is asked with Allow, Deny and "Allow, and don't ask again" for the rule Claude
# Code offers; the card waits a moment after the pointer leaves the row and stays while the real pointer is on it,
# still the waiting shell's; a real press on "don't ask again" goes back to Claude Code as allow with that rule and
# the shell in front stays in front; the card goes once the pointer leaves it; Deny goes back as deny; and a command
# too long to read on the card offers Review in the shell, which a press shows. Shows no window and uses no Claude
# Code. Needs the release build, bash and python3. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.png "$KEEP"/ 2>/dev/null; }; rm -rf "$work"' EXIT
sed "s|POST|$here/claude_hooks/post_turn.py|g; s|OUT|$work|g" "$here/hover_answers/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 150 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def answers(name):
    # (The terminal wraps a long line: the rows are joined, and each answer starts at "ANSWER".)
    path = work / f"{name}.txt"
    joined = "".join((path.read_text() if path.exists() else "").splitlines())
    return ["ANSWER" + part.split("$")[0] for part in joined.split("ANSWER")[1:]]
a = facts("ask")
check(a.get("shown") is True and (a.get("request") or {}).get("what") == "cargo test --release -p harbor --test renders",
      f"the waiting shell's card shows what is asked, got shown {a.get('shown')} request {a.get('request')}")
check(a.get("answers") == ["allow", "deny", "always"] and a.get("rule") == "Bash(cargo test:*)",
      f"with Allow, Deny and don't ask again for the offered rule, got {a.get('answers')} rule {a.get('rule')!r}")
check(facts("grace").get("shown") is True, "the card waits a moment after the pointer leaves the row")
h = facts("held")
check(h.get("shown") is True and h.get("name") == a.get("name") and h.get("answers") == ["allow", "deny", "always"],
      f"and stays, still the waiting shell's, while the pointer is on it, got shown {h.get('shown')} name {h.get('name')!r} answers {h.get('answers')}")
said = answers("always")
check(len(said) == 1 and '"behavior": "allow"' in said[0] and "cargo test:*" in said[0],
      f"a press on don't ask again goes back to Claude Code as allow with the rule, got {said}")
check(facts("answered").get("request") is None and facts("after-always").get("at") == 1,
      f"the card stops asking and the shell in front stays in front, got {facts('answered').get('request')} at {facts('after-always').get('at')}")
check(facts("gone").get("shown") is False, "the card goes once the pointer leaves it")
denied = answers("deny")
check(len(denied) == 2 and '"behavior": "deny"' in denied[-1], f"a press on Deny goes back to Claude Code as deny, got {denied}")
l = facts("long")
check(l.get("shown") is True and l.get("answers") == ["review"], f"a command too long to read on the card is reviewed in the shell, got {l.get('answers')}")
check(facts("reviewed").get("at") == 0, f"and a press on Review shows that shell, got {facts('reviewed').get('at')}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the hover card answers a waiting request with Allow, Deny and don't ask again, waits for the pointer and stays under it, and sends a command too long to read to its shell")
PYEOF
