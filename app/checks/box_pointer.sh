#!/usr/bin/env bash
# Check: the pointer's shape over the writing box, and the box's own cursor. A real pointer move is sent through the window (which is never
# shown) to the box's words, to its button that sends, and to the terminal's rows, and the shape the window gives
# the pointer is read after each. It fails unless the pointer is a text bar over the words, a hand over the button,
# and a text bar over the terminal (an item laid over the box to take the wheel once made it an arrow everywhere);
# and unless the box's cursor blinks at the desktop's own rate, or stays lit where the desktop has blinking off, and
# is lit the moment the words change, and stays drawn while the box's own menu (the secondary button's) is open.
# Uses no Claude Code; the person's settings are not touched. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/box_pointer/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 60 "$app" > "$work/run.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
try: s = json.loads((work / "shapes.json").read_text())
except Exception as e: s = {}; failures.append(f"nothing was written ({e})")
names = {0: "an arrow", 4: "a text bar", 13: "a hand"}
said = lambda n: names.get(n, f"shape {n}")
check(s.get("canSend") is True, "the box holds words to send")
check(s.get("words") == 4, f"over the box's words the pointer is a text bar, got {said(s.get('words'))}")
check(s.get("button") == 13, f"over the button that sends the pointer is a hand, got {said(s.get('button'))}")
check(s.get("terminal") == 4, f"over the terminal's rows the pointer is a text bar, got {said(s.get('terminal'))}")
# The box's cursor blinks at the desktop's own rate (and not at all where the desktop has blinking off), and is lit
# the moment the words change.
try: b = json.loads((work / "blink.json").read_text())
except Exception as e: b = {}; failures.append(f"nothing was written about the cursor's blink ({e})")
flash, turns = b.get("flash", -1), b.get("turns") or []
if flash > 0:
    gaps = [turns[i + 1][0] - turns[i][0] for i in range(len(turns) - 1)]
    check(b.get("focused") is True and len(turns) >= 3 and all(turns[i][1] != turns[i + 1][1] for i in range(len(turns) - 1)),
          f"with the keyboard in the box its cursor goes out and comes back, got {turns} in 2.6 seconds at the desktop's blink time of {flash}")
    check(gaps and all(abs(g - flash / 2) <= max(120, flash * 0.2) for g in gaps), f"at the desktop's own rate, half its blink time lit and half not, got gaps of {gaps} for a blink time of {flash}")
else:
    check(flash == 0 and turns == [] and b.get("lit") is True, f"where the desktop has blinking off the cursor stays lit, got blink time {flash} and {turns}")
try: typed = json.loads((work / "typed.json").read_text())
except Exception as e: typed = {}; failures.append(f"nothing was written about the cursor after typing ({e})")
check(typed.get("lit") is True, f"the cursor is lit the moment the words change, got lit {typed.get('lit')}")
# The box's menu takes the keyboard; the box's cursor stays drawn, and still blinks, while the menu is open and after.
try: menu = json.loads((work / "menu.json").read_text())
except Exception as e: menu = {}; failures.append(f"nothing was written about the cursor under the box's menu ({e})")
check(menu.get("focused") is False, f"the box's menu has the keyboard while open, got the box typing {menu.get('focused')}")
check(menu.get("shown") is True, f"the box's cursor is still drawn while the box's menu is open, got shown {menu.get('shown')}")
if flash > 0:
    check(len(menu.get("turns") or []) >= 1, f"and still blinks there, got {menu.get('turns')}")
try: after = json.loads((work / "after.json").read_text())
except Exception as e: after = {}; failures.append(f"nothing was written about the cursor after the box's menu ({e})")
check(after.get("focused") is True and after.get("shown") is True, f"with the menu closed the keyboard and the cursor are in the box, got typing {after.get('focused')}, shown {after.get('shown')}")
log = [x for x in (work / "run.log").read_text().splitlines() if x.strip()]
check(not log, "the run printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the pointer is a text bar over the writing box's words and over the terminal, and a hand over the button that sends; the box's cursor blinks at the desktop's rate and is lit when the words change")
PYEOF
