#!/usr/bin/env bash
# Check: the writing box works in Claude Code's full-screen mode, the one a new installation starts in. A stand-in for
# Claude Code (prompt_box/claude with --full-screen) draws on the alternate screen as 2.1.353 does. It fails unless:
#   - the box is live at the prompt, its foot names the mode and the model, and the prompt's own rows are not drawn;
#   - messages of one line and of two arrive once each, as written;
#   - the list for a slash and for an at sign, which Claude Code draws above its prompt, shows as the box's menu and nowhere else,
#     and Tab takes from it;
#   - the wheel over the terminal and over the box, Page Up and Down, and Ctrl with Home and End move the conversation;
#   - a drag is told to Claude Code, and with Shift held it selects text in the terminal;
#   - a permission is asked in the box, with Claude Code's own question not drawn, and the answer arrives;
#   - another full-screen program, opened from the shell or by Claude Code, gets the keys and no live box, even with a picture
#     of Claude Code's prompt on its screen, all of which is drawn; and the box is back when that program ends.
# The window is hidden. Needs the release build and python3. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  for pid in $(pgrep -u "$(id -u)" -f "($here/prompt_box/claude|full_screen_program) $work" || true); do kill "$pid" 2>/dev/null || true; done
  [ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.png "$work"/*.json "$work"/*.txt "$KEEP"/ 2>/dev/null; } || true
  rm -rf "$work"
}
trap cleanup EXIT
model="Marble $((RANDOM % 90 + 10))"
one="please read the notes, number $RANDOM"
last="one more thing, number $RANDOM"
sed "s|STANDIN|$here/prompt_box/claude|g; s|PROGRAM|$here/claude_full_screen/full_screen_program|; s|OUT|$work|g; s|MODEL|$model|; s|ONE|$one|; s|LAST|$last|" "$here/claude_full_screen/steps.json" > "$work/steps.json"
mkdir "$work/home"
(cd "$work" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" "$model" "$one" "$last" <<'PYEOF'
import json, pathlib, re, sys
work, model, one, last = pathlib.Path(sys.argv[1]), *sys.argv[2:]
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def text(name): return (work / name).read_text() if (work / name).exists() else ""
def live(f): return (f.get("shows"), f.get("typing"), f.get("termKeys"), f.get("dim")) == (True, True, False, 1)
def off(f): return f.get("shows") is False and f.get("termKeys") is True and f.get("dim", 1) < 1
def undrawn_from(f, row, what):
    """Every row of the screen is drawn down to this one, and none from there."""
    painted = f.get("painted") or []
    check(row > 0 and len(painted) > row and all(top == -1 for top in painted[row:]) and all(top >= 0 for top in painted[:row]),
          f"{what}: row {row} and the ones under it must be left undrawn and the ones above drawn, got {painted}")
def row_of(name, words, nth=-1):
    rows = [y for y, row in enumerate(text(name).split("\n")) if words in row]
    return rows[nth] if rows else -1
o = facts("open")
check(live(o) and o.get("prefix") == "\u276f", f"the box is live at Claude Code's prompt, got {[o.get(k) for k in ('shows', 'typing', 'termKeys', 'dim', 'prefix')]}")
foot = o.get("foot") or {}
check("manual mode on" in foot.get("left", "") and foot.get("model") == f"{model} \u00b7 low effort", f"its foot names the mode and the model, got {foot}")
undrawn_from(o, row_of("open.txt", "\u276f") - 1, "at the prompt")
heard = text("heard.txt").splitlines()
check(heard == [one, "first TWO", "then this", "ANSWER allow", last], f"each message arrives once and as written, and so does the answer, got {heard}")
check(facts("two").get("text") == "first TWO\nthen this" and live(facts("two")), "a draft of two lines stays in the box")
for name, names in (("slash", ["/clear", "/claude-api"]), ("at", ["README.md"])):
    h = facts(name); menu = h.get("menu") or {}
    items = [i.get("name") for i in menu.get("items", [])]
    check(menu.get("shown") is True and items == names, f"the list for {name} shows as the box's menu, got {menu.get('shown')} {items}")
    check(menu.get("ink") and all(i > 0 for i in menu["ink"]), f"the menu's rows for {name} are really drawn, got {menu.get('ink')}")
undrawn_from(facts("slash"), row_of("slash.txt", "/clear "), "with a list above the prompt")
check(facts("tab").get("text") == "/clear ", f"Tab takes the chosen command, got {facts('tab').get('text')!r}")
def top(name):
    found = re.search(r"Line (\d+) of", text(name)); return int(found.group(1)) if found else None
start = top("open.txt")
moved = [top(n) - start if top(n) is not None and start is not None else None for n in ("wheel.txt", "wheelbox.txt", "pageup.txt", "pagedown.txt")]
check(moved == [-6, -9, -19, -9], f"the wheel over the terminal, the wheel over the box, Page Up and Page Down move the conversation by so many lines, got {moved}")
check(top("home.txt") == 1 and top("end.txt") == start, f"Ctrl Home goes to the conversation's start and Ctrl End back to its end, got {top('home.txt')} and {top('end.txt')}")
check(live(facts("wheel")), "the box stays live while the conversation is scrolled up")
drags = sum(line.startswith("<32") for line in text("heard.txt.mouse").splitlines())
check(text("drag.txt") == "" and drags == 2, f"a drag belongs to Claude Code, got {text('drag.txt')!r} selected and {drags} moves told")
check(re.fullmatch(r"Line \d+ of.*", text("shift.txt")) is not None, f"a drag with Shift held selects in the terminal, got {text('shift.txt')!r}")
check(text("shift.txt") != "" and facts("copied").get("copied") == text("shift.txt"), f"and Ctrl Shift C copies what was selected, got {facts('copied').get('copied')!r}")
a = facts("ask")
check(a.get("asking") is True and a.get("shows") is True, f"a permission is asked in the box, got {a.get('asking')}")
undrawn_from(a, row_of("ask.txt", "Do you want to") - 4, "with a question of Claude Code's own")
check(live(facts("answered")) and facts("answered").get("asking") is False, "once answered the box is live at the prompt again")
for name, keys, key, what in (("pager", "pager.keys", "x", "a full-screen program run from the shell"), ("editor", "heard.txt.editor", "z", "an editor Claude Code opened")):
    f = facts(name)
    check(off(f) and text(keys).split() == [key], f"{what} gets the keys and no live box, got {[f.get(k) for k in ('shows', 'typing', 'termKeys', 'dim')]} and the keys {text(keys).split()}")
    check(f.get("painted") and min(f["painted"]) >= 0, f"every row of {what} is drawn, got {f.get('painted')}")
check(live(facts("back")) and live(facts("after")) and facts("after").get("text") == last, "the box is live again when such a program has ended")
check(live(facts("left")) and facts("left").get("tailKind") == "shell", f"and at the shell's prompt when Claude Code is left, got {facts('left').get('tailKind')!r}")
log = [x for x in text("app.log").splitlines() if x.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: in Claude Code's full-screen mode the box is live, carries the mode and the model, sends messages as written, shows the lists and the questions, scrolls the conversation, and leaves other full-screen programs their screen and keys")
PYEOF
