#!/usr/bin/env bash
# Check: the terminal's input goes by the physical key, a program asking for every mouse move gets it, and a
# selection dragged past an edge scrolls. Each part runs the app's own terminal on a small stand-in program and drives
# it through the test driver: keys with a native scan code and the layout's character (what Qt gives on a French or
# Russian layout), real mouse events through the window (a move with no button, a press, a held drag), and reads what
# the program received or what the screen shows. Shows no window and uses no Claude Code. Needs the release build
# and python3. Set KEEP=<folder> to keep what each part saved.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.txt "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT

# run NAME PROGRAM: the terminal runs PROGRAM and the steps in input/NAME.json drive it.
run() {
  sed "s|OUT|$work|g" "$here/input/$1.json" > "$work/$1.steps.json"
  (cd "$work" && QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_PROGRAM="$2" ECTO_SCRIPT="$work/$1.steps.json" \
     timeout 60 "$app" > "$work/$1.log" 2>&1) || true
}
raw="stty -isig -icanon -echo"
run keys_kitty "$raw; printf '\\033[>5u'; cat -v"
run keys_legacy "$raw; cat -v"
# The same moves and press with the program asking for presses only (1000) and for every move (1003).
for mode in 1000 1003; do
  sed "s|OUT/hover.txt|$work/hover_$mode.txt|g" "$here/input/hover.json" > "$work/hover_$mode.steps.json"
  (cd "$work" && QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_PROGRAM="$raw; printf '\\033[?${mode}h\\033[?1006h'; cat -v" \
     ECTO_SCRIPT="$work/hover_$mode.steps.json" timeout 60 "$app" > "$work/hover_$mode.log" 2>&1) || true
done
run drag_scroll "seq 1 400; sleep 60"

python3 -I - "$work" <<'PY'
import re, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def text(name):
    path = work / name
    return path.read_text() if path.exists() else None
def lines(name):
    t = text(name)
    return None if t is None else [l.strip() for l in t.splitlines()]

# Keys by the physical key. Kitty's protocol reports the character, and the key's place on a US keyboard.
kitty = text("kitty.txt")
check(kitty is not None, "the Kitty keys run saved nothing")
if kitty is not None:
    check("^[[97::113;5u" in kitty, f"Ctrl and the key in the Q place on a French layout must report 97 with base 113, got:\n{kitty.strip()}")
    check("^[[1089::99;5u" in kitty, "Ctrl and the key in the C place on a Russian layout must report 1089 with base 99")
    check("^[[1092::97;3u" in kitty, "Alt and the key in the A place on a Russian layout must report 1092 with base 97")
    check("q" in kitty.replace("^[[", ""), "a key with no scan code must still go by its character")
legacy = text("legacy.txt")
check(legacy is not None, "the legacy keys run saved nothing")
if legacy is not None:
    check("^A" in legacy, "Ctrl and the key in the Q place on a French layout must be Ctrl+A")
    check("^C" in legacy, "Ctrl and the key in the C place on a Russian layout must be Ctrl+C")
    check("a" in legacy.replace("^A", "").replace("^C", ""), "the key in the Q place on a French layout must type a")

# Hover: moves with no button down reach a program only in any-motion mode; a press still reaches it in both.
for mode in ("1000", "1003"):
    t = text(f"hover_{mode}.txt")
    check(t is not None, f"the {mode} run saved nothing")
    if t is None: continue
    moves = re.findall(r"\^\[\[<35;(\d+);(\d+)M", t)
    presses = re.findall(r"\^\[\[<0;\d+;\d+M", t)
    check(len(presses) == 1, f"mode {mode}: the press must reach the program once, got {len(presses)}:\n{t.strip()}")
    if mode == "1000":
        check(not moves, f"mode 1000 asks for presses only, but moves with no button reached the program: {moves}")
    else:
        check(len(moves) == 2, f"mode 1003: two cells were visited, so two moves must arrive (a move inside a cell says nothing), got {moves}")
        check(len(set(moves)) == len(moves), f"mode 1003: the moves must name different cells, got {moves}")

# Dragging a selection past the bottom and top edges.
def numbers(s):
    return [int(l) for l in s.splitlines() if l.strip().isdigit()]
before = text("before.txt")
down_a, down_b = text("down_a.txt"), text("down_b.txt")
if None in (before, down_a, down_b):
    check(False, "the drag run did not save its files")
else:
    top_before = numbers(before)
    check(bool(top_before), "the drag run's screen showed no numbers")
    sel_a, sel_b = numbers(down_a), numbers(down_b)
    check(bool(sel_a) and max(sel_a) > max(top_before), f"held past the bottom, the selection must reach rows below those first showing (last shown {max(top_before)}), got up to {max(sel_a) if sel_a else None}")
    check(bool(sel_b) and bool(sel_a) and max(sel_b) > max(sel_a), "held still past the bottom, the selection must keep growing")
    screen = numbers(text("down_screen.txt") or "")
    check(bool(screen) and min(screen) > min(top_before), "held past the bottom, the screen must have scrolled down")
    ra, rb = text("released_a.txt"), text("released_b.txt")
    check(ra is not None and ra == rb, "after letting go the screen must stop scrolling")
    up = numbers(text("up_screen.txt") or "")
    up_sel = numbers(text("up_a.txt") or "")
    check(bool(up) and min(up) < min(numbers(rb or "") or [0]) , "held past the top, the screen must have scrolled up")
    check(bool(up_sel) and min(up_sel) <= min(up), "held past the top, the selection must reach the rows scrolled into view (the selection is read after the screen, and keeps scrolling meanwhile)")
for name in sorted(work.glob("*.log")):
    log = [l for l in name.read_text().splitlines() if l.strip()]
    check(not log, f"{name.name}: the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: keys go by their place on any layout, a program that asks for every move gets it only then, and a drag held past an edge scrolls")
PY
