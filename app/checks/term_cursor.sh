#!/usr/bin/env bash
# Check: the terminal's own cursor, shown while a program takes the keys, blinks as the writing box's does: at the
# desktop's blink time, and steady where the desktop has blinking off. A program in a real shell asks nothing at
# first and then asks for a steady cursor (CSI 2 q). It fails unless the cursor is first lit and dark by turns
# while the terminal has the keyboard, and then lit all along once the program has asked for it steady. Shows no
# window and uses no Claude Code. Needs the release build, bash and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed "s|OUT|$work|g" "$here/term_cursor/steps.json" > "$work/steps.json"
mkdir -p "$work/home" "$work/folder"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 60 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def run(prefix, n):
    out = []
    for i in range(n):
        try: out.append(json.loads((work / f"{prefix}-{i}.json").read_text()))
        except Exception as e: failures.append(f"{prefix}-{i}: nothing was written ({e})")
    return out
blink, steady = run("blink", 10), run("steady", 8)
flash = blink[0].get("cursorFlash", -1) if blink else -1
check(all(b.get("focused") and b.get("cursorShown") for b in blink), f"while the program runs the terminal has the keyboard and shows its cursor, got {[(b.get('focused'), b.get('cursorShown')) for b in blink]}")
if flash > 0:
    lit = [b.get("cursorLit") for b in blink]
    check(all(b.get("cursorBlinks") for b in blink) and True in lit and False in lit,
          f"with the desktop's blink time {flash} ms the cursor is lit and dark by turns, got blinks {[b.get('cursorBlinks') for b in blink]} lit {lit}")
else:
    check(not any(b.get("cursorBlinks") for b in blink), f"with blinking off on the desktop the cursor does not blink, got {[b.get('cursorBlinks') for b in blink]}")
check(all(s.get("cursorBlinks") is False and s.get("cursorLit") is True for s in steady),
      f"once the program asks for a steady cursor it is lit all along, got {[(s.get('cursorBlinks'), s.get('cursorLit')) for s in steady]}")
log = [x for x in (work / "app.log").read_text().splitlines() if x.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print(f"ok: the terminal's cursor blinks at the desktop's blink time ({flash} ms) while a program has the keys, and stays lit once the program asks for it steady")
PYEOF
