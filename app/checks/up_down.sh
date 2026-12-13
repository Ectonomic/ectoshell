#!/usr/bin/env bash
# Check: what plain Up and Down do in the writing box (the settings' "Up and Down in the writing box"), through the real
# window with real key events and no window shown. In "Move the cursor" (the first run, with nothing set) they move the
# cursor between the lines of several lines and go to the start or the end of the words from the first or last line, and
# never recall a command; Ctrl Up and Ctrl Down still walk the history. Switched in the same run (as the settings' pointer
# press does, which is also made with a real pointer through the settings window) to "Walk command history", Up and Down
# on the first and last line recall the previous and the next command. The second run starts on the file the first one
# left and fails unless the choice was kept: Up and Down walk the history at the first press, an empty box and a box with
# words (only commands starting with them), nothing matching leaves the words and goes to their start, inside a
# command of two lines they move between the lines first and recall only from the first or last, and Ctrl Up still
# walks it. The switch beside the carets at the box's foot changes the same setting with a real press. The tooltip of the caret at the box's foot names Ctrl Up in both modes. The history is a file in a home
# folder of the check's own; the person's settings and history are never read or written. Needs the release build
# and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/folder"
printf '%s\n' '#1794600000' 'git status' 'make test' 'git log --oneline' 'ls' > "$work/home/.bash_history"
cp "$work/home/.bash_history" "$work/history.before"
run() {
  mkdir -p "$work/$1"
  sed "s|OUT|$work/$1|g" "$here/up_down/$1.json" > "$work/$1.steps.json"
  (cd "$work/folder" && HOME="$work/home" LC_ALL=C.UTF-8 ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
     ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/$1.steps.json" timeout 90 "$app" > "$work/$1.log" 2>&1) || true
}
run a
cp "$work/settings.ini" "$work/settings.after-a.ini" 2>/dev/null || true
run b
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def f(run, name):
    try: return json.loads((work / run / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{run}/{name}: nothing was written ({e})"); return {}
def text(run, name): return f(run, name).get("text")
def cur(run, name): return f(run, name).get("cursor")
check((work / "home/.bash_history").read_text() == (work / "history.before").read_text(), "a check's commands never reach the shell's history file")
# Run a: nothing set, so the cursor moves.
start = f("a", "a-start")
check(start.get("historyCount") == 4 and start.get("typing") is True, f"the box holds the shell's four commands and has the keyboard, got {start.get('historyCount')} and typing {start.get('typing')}")
check(text("a", "a-single-up") == "echo one" and cur("a", "a-single-up") == 0, f"cursor mode: Up on one line goes to its start and recalls nothing, got {text('a','a-single-up')!r} at {cur('a','a-single-up')}")
check(text("a", "a-single-down") == "echo one" and cur("a", "a-single-down") == 8, f"cursor mode: Down on one line goes to its end, got at {cur('a','a-single-down')}")
three = "aaa\nbbb\nccc"
spans = [(4, 7), (0, 3), (0, 0), (4, 7), (8, 11), (11, 11)]
for i, (lo, hi) in enumerate(spans):
    n = f"a-multi-{i + 1}"
    c = cur("a", n)
    check(text("a", n) == three and c is not None and lo <= c <= hi, f"cursor mode, three lines, press {i + 1} ({'Up' if i < 3 else 'Down'}): the cursor goes to {lo}..{hi} and the words stay, got {c} and {text('a', n)!r}")
check(text("a", "a-ctrl-up") == "ls", f"cursor mode: Ctrl Up still walks the history, got {text('a','a-ctrl-up')!r}")
check(text("a", "a-ctrl-down") == "", f"cursor mode: Ctrl Down brings the empty box back, got {text('a','a-ctrl-down')!r}")
check(text("a", "a-live-before") == "", f"cursor mode: Up in an empty box recalls nothing, got {text('a','a-live-before')!r}")
check(text("a", "a-live-history") == "ls", f"switched to history in the same run, with no restart, Up recalls at once, got {text('a','a-live-history')!r}")
check(text("a", "a-live-back") == "ls" and cur("a", "a-live-back") == 0, f"switched back, Up goes to the start and recalls nothing more, got {text('a','a-live-back')!r} at {cur('a','a-live-back')}")
card = f("a", "a-card")
check(card.get("upDown") == "cursor" and card.get("upDownChoices") == ["cursor", "history"], f"the settings window offers the two choices and starts on moving the cursor, got {card.get('upDown')} {card.get('upDownChoices')}")
check(f("a", "a-card-history").get("upDown") == "history", f"a real press on 'Walk command history' sets it, got {f('a','a-card-history').get('upDown')}")
check(text("a", "a-pressed-history") == "ls", f"and the box walks the history from that press, got {text('a','a-pressed-history')!r}")
off = f("a", "a-switch-off")
check(off.get("upDown") == "cursor" and off.get("text") == "" and off.get("typing") is True, f"a real press on the switch beside the carets turns walking off: Up in an empty box recalls nothing and the box keeps the keyboard, got {off.get('upDown')} {off.get('text')!r} typing {off.get('typing')}")
check(f("a", "a-switch-off-card").get("upDown") == "cursor", f"and the settings window shows the same, got {f('a','a-switch-off-card').get('upDown')}")
on = f("a", "a-switch-on")
check(on.get("upDown") == "history" and on.get("text") == "ls", f"a second press turns walking on: Up recalls at once, got {on.get('upDown')} {on.get('text')!r}")
kept = (work / "settings.after-a.ini").read_text() if (work / "settings.after-a.ini").exists() else ""
check("upDown=history" in kept, f"the choice is kept in the settings file, got {kept!r}")
# Run b: started on what run a left.
check(f("b", "b-start").get("historyCount") == 4, "the second run reads the shell's history too")
check([text("b", f"b-empty-{i}") for i in (1, 2, 3, 4)] == ["ls", "git log --oneline", "ls", ""], f"history mode, empty box: Up Up Down Down, got {[text('b', f'b-empty-{i}') for i in (1, 2, 3, 4)]}")
check([text("b", f"b-git-{i}") for i in (1, 2, 3, 4)] == ["git log --oneline", "git status", "git log --oneline", "git"], f"history mode, words 'git' written: only commands starting with them, and the words back at the bottom, got {[text('b', f'b-git-{i}') for i in (1, 2, 3, 4)]}")
check(text("b", "b-nomatch") == "echo one" and cur("b", "b-nomatch") == 0, f"history mode, nothing starts with the words: they stay and the cursor goes to their start, got {text('b','b-nomatch')!r} at {cur('b','b-nomatch')}")
two = "true\ntrue"
check(text("b", "b-multi-1") == two and cur("b", "b-multi-1") == len(two), f"history mode: Up recalls the command of two lines, cursor at its end, got {text('b','b-multi-1')!r} at {cur('b','b-multi-1')}")
check(text("b", "b-multi-2") == two and 0 <= (cur("b", "b-multi-2") or -1) <= 4, f"inside two lines Up moves between the lines first, got {text('b','b-multi-2')!r} at {cur('b','b-multi-2')}")
check(text("b", "b-multi-3") == "ls", f"and from the first line recalls the one before, got {text('b','b-multi-3')!r}")
check(text("b", "b-multi-4") == two and cur("b", "b-multi-4") == len(two), f"Down from a command of one line recalls the next, got {text('b','b-multi-4')!r}")
check(text("b", "b-multi-5") == "", f"and Down from the last line of the newest goes back to the words that were written, got {text('b','b-multi-5')!r}")
check(text("b", "b-ctrl-up") == two, f"history mode: Ctrl Up still walks the history, got {text('b','b-ctrl-up')!r}")
for run in ("a", "b"):
    tips = [t for t in f(run, f"{run}-controls").get("main", {}).get("tips", []) if t.get("text") == "Previous command"]
    check(tips and tips[0].get("keys") == "Ctrl Up", f"run {run}: the caret's tooltip names Ctrl Up, which holds in both modes, got {tips}")
    log = [x for x in (work / f"{run}.log").read_text().splitlines() if x.strip()]
    check(not log, f"run {run} printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: Up and Down move the cursor by default, or walk the command history from the first and last line when the settings say so, applied at once and kept; Ctrl Up and Ctrl Down walk the history in both")
PYEOF
