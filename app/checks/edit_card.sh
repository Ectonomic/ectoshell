#!/usr/bin/env bash
# Check: the card that asks before an edit shows the lines the edit would change. A stand-in posts Claude Code's own
# permission request for the Edit tool from inside the app's terminal, for a file it has just written. It fails
# unless the card is handed the file's lines before and after (one line taken out, two put in, with their
# neighbors and their numbers), the box grows to show them, the file itself is untouched while the card asks, and
# a yes still goes back to Claude Code. Shows no window and uses no Claude Code; the person's settings are not
# touched. Needs the release build and python3. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
sed "s|POST|$here/claude_hooks/post_turn.py|g; s|OUT|$work|g" "$here/edit_card/steps.json" > "$work/steps.json"
(cd "$work" && ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
a = facts("asked")
lines = (a.get("requestLines") or {}).get("lines") or []
shown = [(l["kind"], l["old"], l["new"], l["text"].strip()) for l in lines]
check(a.get("requestKind") == "permission" and a.get("requestTool") == "Edit" and a.get("requestWhat", "").endswith("/index.html"), f"the card asks about the edit of the file, got {a.get('requestTool')} {a.get('requestWhat')!r}")
check(("del", 3, 0, "<small>15 s</small>") in shown and ("add", 0, 3, "<small>15 seconds</small>") in shown and ("add", 0, 4, "<span>Play</span>") in shown,
      f"it is handed the line taken out and the two put in, with their numbers, got {shown}")
check(("same", 2, 2, '<a class="reel-play">') in shown and ("same", 4, 5, "</a>") in shown, f"with their neighbors, got {shown}")
check(facts("box").get("boxHeight", 0) >= 200, f"the box grows to show the lines, got a box {facts('box').get('boxHeight')} tall")
check("15 s</small>" in (work / "index.html").read_text(), "the file itself is untouched while the card asks")
check(facts("answered").get("requestId") == 0 and (facts("answered").get("requestLines") or {}).get("lines") is not None, "a yes answers the request")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the card that asks before an edit shows the lines it would change, with their neighbors and numbers, before the file is touched")
PYEOF
