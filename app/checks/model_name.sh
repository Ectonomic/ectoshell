#!/usr/bin/env bash
# Check: the model Claude Code is running is in view, at the foot of the writing box for the shell in front and on the hover card
# for any shell. A stand-in named "claude" runs the terminal's own status line program with model names made up by this run, so
# no name can be in the code. It fails unless: the foot and the card name nothing in a plain shell, while Claude Code has given no
# name, and once Claude Code has ended; the foot then names the model with its effort, on the line of Claude Code's own
# hints and clear of the hints and the buttons; a second status line changes the name, and one with no effort takes the effort
# away; and in a narrow box the hints are cut short and the model's name is not.
# Shows no window and uses no Claude Code. Needs the release build and python3. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  for pid in $(pgrep -u "$(id -u)" -f "$here/model_name/claude" || true); do
    [ "$(readlink "/proc/$pid/cwd" 2>/dev/null)" = "$work/folder" ] && kill "$pid" 2>/dev/null || true
  done
  [ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.png "$work"/*.json "$KEEP"/ 2>/dev/null; } || true
  rm -rf "$work"
}
trap cleanup EXIT
first="Juniper $((RANDOM % 90 + 10)).$((RANDOM % 9))"
second="Basalt $((RANDOM % 90 + 10))"
sed "s|STANDIN|$here/model_name/claude|g; s|OUT|$work|g; s|FIRST|$first|; s|SECOND|$second|; s|NARROW|${NARROW:-1020}|" "$here/model_name/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" "$first" "$second" <<'PYEOF'
import json, sys, pathlib
work, first, second = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def foot(name): return facts(name).get("foot") or {}
def row(name): return dict((r[0], r[1]) for r in facts(name).get("facts", [])).get("Model")
def clear(f):
    # The hints end before the model starts, and the model before the buttons.
    return f["leftAt"][0] + f["leftAt"][1] <= f["modelAt"][0] and f["modelAt"][0] + f["modelAt"][1] <= f["buttonsAt"] and f["leftAt"][1] > 0
check(foot("shell").get("model") == "", f"a plain shell names no model, got {foot('shell').get('model')!r}")
u = foot("unnamed")
check("auto mode on" in u.get("left", "") and u.get("model") == "", f"a Claude Code that has given no name shows none, got {u}")
f = foot("first")
check(f.get("model") == f"{first} \u00b7 medium effort" and f.get("modelCut") is False, f"the foot names the model of the status line with its effort, got {f.get('model')!r}")
check("auto mode on" in f.get("left", "") and clear(f), f"beside Claude Code's own hints, over nothing, got {f}")
n = foot("narrow")
check(n.get("model") == f"{first} \u00b7 medium effort" and n.get("modelCut") is False and n.get("leftCut") is True and clear(n), f"in a narrow box the hints are cut short and the model is not, got {n}")
s = foot("second")
check(s.get("model") == second, f"the next status line changes the name, and one with no effort names none, got {s.get('model')!r}")
check(foot("other").get("model") == "", f"a plain shell beside it names no model, got {foot('other').get('model')!r}")
check(facts("card").get("shown") is True and row("card") == second, f"the hover card of the shell that is not in front names it, got {row('card')!r}")
check(facts("plain-card").get("shown") is True and row("plain-card") is None, f"the plain shell's card names none, got {row('plain-card')!r}")
check(foot("ended").get("model") == "" and row("ended-card") is None, f"once Claude Code has ended the name is gone, got {foot('ended').get('model')!r} {row('ended-card')!r}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the writing box's foot and the hover card name the model Claude Code's status line gives, follow a change of model, keep the name whole in a narrow box, and name none for a plain shell")
PYEOF
