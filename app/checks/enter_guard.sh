#!/usr/bin/env bash
# Check: Enter answers no request in the second after a key that was pressed before the request appeared, so a
# request that comes up while the person types is never answered by the Enter meant for their words. A request
# seen first and then answered with Enter is answered at once. A stand-in posts Claude Code's own permission
# request from inside the app's terminal (claude_hooks/post_turn.py). Shows no window and uses no Claude Code.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|POST|$here/claude_hooks/post_turn.py|g; s|OUT|$work|g" "$here/enter_guard/steps.json" > "$work/steps.json"
(cd "$work" && HISTFILE=/dev/null QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PY'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def state(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: no state was written ({e})"); return {}
def answers(name):
    p = work / f"{name}.txt"
    return [l for l in (p.read_text() if p.exists() else "").splitlines() if l.startswith("ANSWER")]
a = state("at-once")
check(a.get("requestId") == 0, f"Enter on a request seen first, with no key pressed before it, must answer it at once, got request {a.get('requestId')}")
check(len(answers("at-once")) == 1 and '"allow"' in answers("at-once")[0], f"that Enter must send allow, got {answers('at-once')}")
h = state("held")
check(h.get("status") == "waiting" and h.get("requestId", 0) > 0, f"Enter (twice) less than a second after a key pressed before the request appeared must answer nothing, got {h.get('status')} request {h.get('requestId')}")
l = state("later")
check(l.get("requestId") == 0, f"once the second has passed, Enter must answer, got request {l.get('requestId')}")
later = answers("later")
check(len(later) == 2 and '"allow"' in later[1], f"the held request must then be allowed, got {later}")
log = (work / "app.log").read_text() if (work / "app.log").exists() else ""
check(log.strip() == "", f"the app must print nothing, got: {log.strip()[:400]}")
if failures:
    print("FAIL"); [print(" -", f) for f in failures]; sys.exit(1)
print("ok: Enter waits a second after a key pressed before a request, and answers at once otherwise")
PY
