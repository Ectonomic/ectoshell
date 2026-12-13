#!/usr/bin/env bash
# Check: a message between shells in two Ectoshell windows. One window's Claude sends a message to the other
# window's shell by its name in Claude Code; it shows on that shell's row with its mark, until the person turns
# to that window. Neither window lists the other's shell. (A message between two shells of one window is checked by
# sessions.sh.) The two apps meet in a folder of the check's own, never
# the person's real one, show no window, and use no Claude Code. Needs the release build and python3. Set
# KEEP=<folder> to keep the pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
mkdir -m 700 "$work/meet" "$work/a" "$work/b"
for name in first second; do
  sed "s|POST|$here/claude_hooks/post_turn.py|g; s|OUT|$work|g" "$here/windows/$name.json" > "$work/$name.steps.json"
done
run() { (cd "$work/$2" && QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_PEERS_DIR="$work/meet" ECTO_SCRIPT="$work/$1.steps.json" timeout 90 "$app" > "$work/$1.log" 2>&1) || true; }
run first a &
run second b &
wait
python3 -I - "$work" <<'PY'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
before = facts("second-before")
check((before.get("name"), before.get("message"), before.get("rows")) == ("Harbor", None, 1), f"a window shows its one session, named as Claude Code names it, got {before}")
got = facts("second-message")
message = got.get("message") or {}
check((message.get("from"), message.get("text"), message.get("fresh")) == ("Studio site", "The reel is cut to 15 seconds. Pull main before you render.", True),
      f"a message sent to the session by name shows on its row, marked as new while the person is elsewhere, got {message}")
check(got.get("rows") == 1, f"the other window's session is not listed in the rail, got {got.get('rows')} rows")
seen = facts("second-seen").get("message") or {}
check(seen.get("fresh") is False and seen.get("text", "").startswith("The reel"), f"turning to the window clears the mark and keeps the message, got {seen}")
sender = facts("first")
check((sender.get("name"), sender.get("message"), sender.get("rows")) == ("Studio site", None, 1), f"the sender's own row shows no message and no other session, got {sender}")
for name in ("first", "second"):
    log = [l for l in (work / f"{name}.log").read_text().splitlines() if l.strip()]
    check(not log, f"the {name} app printed messages: " + " | ".join(log[:4]))
left = sorted(p.name for p in (work / "meet").iterdir())
check(left == [], f"both windows take their files out of the meeting folder when they close, left {left}")
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a message one window's Claude sends to another window's session by name shows on that session's row until the person turns to it, and neither window lists the other's session")
PY
