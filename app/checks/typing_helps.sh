#!/usr/bin/env bash
# Check: the program's own typing helps work from the writing box. At a shell's prompt Tab finishes a name, a
# second Tab lists what the words could mean in the terminal, Tab works in the middle of the words, and the shell's
# own line is left empty. With Claude Code in front (a stand-in named "claude" that takes typing as Claude Code
# 2.1.326 does) the words are typed into it as they are written, its own list of commands and of files shows as
# the box's menu, above the box, which stays where it is; the arrows, Tab, Enter and Escape go to Claude Code while
# the list shows, a press on a row takes it, what it makes of the words is read back into the box, and words it already holds are sent with Enter alone. Of the commands Claude Code lists, the menu shows only those whose name holds what is typed, and a choice of Claude Code's that the menu does not show is never taken. Shows no window and uses no
# Claude Code. Needs the release build, bash and python3. Set KEEP=<folder> to keep the window's pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
cleanup() {
  for pid in $(pgrep -u "$(id -u)" -f "$here/prompt_box/claude $work" || true); do kill "$pid" 2>/dev/null || true; done
  [ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT
sed "s|STANDIN|$here/prompt_box/claude|g; s|OUT|$work|g" "$here/typing_helps/steps.json" > "$work/steps.json"
# A shell with none of the person's own setup, a home folder of the check's own, and a folder with names to finish.
mkdir -p "$work/home" "$work/folder/src"
touch "$work/folder/README.md" "$work/folder/release-notes.txt" "$work/folder/report.txt" "$work/folder/src/main.rs"
(cd "$work/folder" && HOME="$work/home" HISTFILE= ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 \
   ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def text(name):
    return (work / name).read_text() if (work / name).exists() else ""
start = facts("start")
prompt = start.get("line", "")
check(start.get("kind") == "shell" and start.get("lineKnown") is True and prompt.rstrip().endswith("$") and prompt.endswith(" "),
      f"at a shell's prompt the shell's own line is read up to its cursor: its prompt and nothing more, got {start.get('kind')!r} {prompt!r}")

# The shell.
one = facts("shell-one")
check(one.get("text") == "cat README.md " and one.get("cursor") == len("cat README.md "), f"Tab finishes the one name the words can mean, with the blank the shell puts after it, got {one.get('text')!r} cursor {one.get('cursor')}")
check(one.get("line") == prompt and one.get("busy") is False, f"the shell's own line is left empty after, got {one.get('line')!r}")
check(one.get("prefix") == start.get("prefix"), f"the box's prompt words are the shell's prompt and never the words typed into it, got {one.get('prefix')!r}")
two = facts("shell-two")
screen = text("shell-two.txt")
check(two.get("text") == "cat re", f"Tab changes nothing when two names share the words, got {two.get('text')!r}")
check("release-notes.txt" in screen and "report.txt" in screen and "README.md" not in screen.split("cat re")[-1],
      f"a second Tab is sent, as a person presses it, and the shell lists what the words could mean in the terminal: {screen.strip()[-200:]!r}")
check(two.get("line") == prompt, f"the shell's own line is left empty after a list, got {two.get('line')!r}")
middle = facts("shell-middle")
check(middle.get("text") == "cat README.md and more" and middle.get("cursor") == len("cat README.md "), f"Tab finishes the name before the cursor and keeps what comes after it, got {middle.get('text')!r} cursor {middle.get('cursor')}")
after = text("shell-after.txt")
check("done-42" in after and "READ" not in after.split("done-42")[-1], f"the shell still runs what the box sends, with nothing left on its line: {after.strip()[-160:]!r}")
check(facts("shell-after").get("history", [])[-1:] == ["echo done-$((40+2))"], "what a Tab typed into the shell is not kept as something sent")
sg, st = facts("suggested"), facts("suggestion-taken")
check(sg.get("suggestion") == "echo done-$((40+2))", f"words that start something sent before are finished in gray, got {sg.get('suggestion')!r}")
check(st.get("text") == "echo done-$((40+2))" and st.get("cursor") == len("echo done-$((40+2))"), f"Tab takes the gray suggestion that is showing, got {st.get('text')!r}")
check(st.get("typedOut") == sg.get("typedOut"), f"and the shell is not asked when it does, got {(st.get('typedOut') or [])[len(sg.get('typedOut') or []):]}")

# Claude Code.
heard = text("heard.txt").split("\n")
keys = text("heard.txt.keys").split("\n")
c = facts("claude")
check(c.get("kind") == "claude" and c.get("line") == "" and c.get("lineKnown") is True, f"Claude Code's own line reads as empty though it shows a suggestion in gray, got {c.get('line')!r}")
l = facts("list")
check(l.get("held") == "/cl" and l.get("line") == "/cl" and keys[:3] == ["/", "c", "l"], f"what is written in the box is typed into Claude Code as it is written, got held {l.get('held')!r}, its line {l.get('line')!r}, keys {keys[:4]}")
row, painted, rows = l.get("tailRow", -1), l.get("painted") or [], round(l.get("listHeight", 0) / 22)
menu = l.get("menu") or {}
check(l.get("listShowing") is True and rows == 2, f"Claude Code's own list of the two commands the words could mean is found, got {rows} rows")
if row >= 0 and rows and len(painted) >= row + 3 + rows:
    check(all(top == -1 for top in painted[row:row + 3 + rows]), f"Claude Code's own prompt box and its list are not drawn in the terminal, got {painted[row:row + 3 + rows]}")
else:
    check(False, f"the list's rows are on the screen, got row {row}, {rows} rows, {len(painted)} painted")
check(menu.get("shown") is True and menu.get("items") == [{"name": "/clear", "about": "Start a new session with empty context"}, {"name": "/claude-api", "about": "Build and debug apps that use the Claude API"}] and menu.get("chosen") == 0,
      f"the list shows as the box's menu, each command with what is said of it and the first chosen, got {menu.get('items')} chosen {menu.get('chosen')}")
check(menu.get("top", -1) >= 0 and menu.get("top", 0) + menu.get("height", 1e9) <= l.get("boxTop", 0), f"the menu opens above the box, got its top {menu.get('top')}, height {menu.get('height')}, and the box's top {l.get('boxTop')}")
check(l.get("boxTop") == c.get("boxTop") and l.get("boxBottom") == c.get("boxBottom"), f"and the box stays where it was, got {c.get('boxTop')} then {l.get('boxTop')}")
ink = menu.get("ink") or []
check(len(ink) == 2 and all(lit > 40 for lit in ink), f"every row of the menu is really drawn in the window's picture (lit pixels on each row), got {ink}")
check(l.get("footer") == "", f"the list is not shown as the box's foot line, got {l.get('footer')!r}")
t = facts("taken")
check(t.get("text") == "/claude-api " and t.get("held") == "/claude-api " and t.get("cursor") == 12, f"Down then Tab go to Claude Code, and the command it took is read back into the box, got {t.get('text')!r} held {t.get('held')!r}")
check(t.get("listShowing") is False and t.get("footer") == "⏸ manual mode on", f"with the list gone the box's foot line is back, got {t.get('footer')!r}")
pr = facts("pressed")
check(pr.get("text") == "/claude-api " and pr.get("listShowing") is False, f"a press on a row of the menu takes that command into the box, got {pr.get('text')!r}")
e = facts("emptied")
check(e.get("held") == "" and e.get("line") == "", f"emptying the box empties Claude Code's own line, got held {e.get('held')!r} line {e.get('line')!r}")
r = facts("ran")
check("RAN /compact" in heard and r.get("text") == "" and r.get("history", [])[-1:] == ["/co"], f"Enter with the list showing goes to Claude Code, which runs the chosen command; the box empties and keeps the words, got {heard} text {r.get('text')!r} history {r.get('history')}")
x = facts("closed")
check(x.get("listShowing") is False and x.get("text") == "/mo" and x.get("held") == "/mo", f"Escape closes Claude Code's list and leaves the words, got {x}")
f = facts("files")
check(f.get("listShowing") is True and round(f.get("listHeight", 0) / 22) == 2, f"a word after an at sign lists the two files it could mean, got {f.get('listHeight')}")
ft = facts("file-taken")
check(ft.get("text") == "see @README.md " and ft.get("listShowing") is False, f"Tab takes the first file, read back into the box, got {ft.get('text')!r}")
check("see @README.md " in heard and facts("sent").get("text") == "", f"words Claude Code already holds are sent whole, got {heard}")
lo = facts("loose")
lm = lo.get("menu") or {}
check(lm.get("all") == ["/model", "/effort"], f"for \"/model\" the stand-in lists a second command whose description holds the word, as Claude Code does, got {lm.get('all')}")
check(lm.get("shown") is True and [i.get("name") for i in lm.get("items", [])] == ["/model"] and lm.get("chosen") == 0 and lm.get("moreBelow") == 0,
      f"the menu shows only the commands whose name holds what is typed: for \"/model\", /model alone, got {[i.get('name') for i in lm.get('items', [])]} chosen {lm.get('chosen')} with {lm.get('moreBelow')} more")
ld = facts("loose-down").get("menu") or {}
check(ld.get("claudeChosen") == 0 and ld.get("chosen") == 0, f"Down does not take Claude Code's choice onto a row the menu does not show, got Claude Code's choice at {ld.get('claudeChosen')}")
check("RAN /model" in heard and "RAN /effort" not in heard and facts("loose-ran").get("text") == "", f"Enter runs the command the menu shows, got {heard}")
un = facts("unseen")
um = un.get("menu") or {}
check(um.get("all") == ["/effort"] and um.get("claudeChosen") == 0 and um.get("shown") is False and um.get("items") == [] and un.get("listUsable") is False,
      f"when no command's name holds what is typed the menu shows nothing, though Claude Code lists a command and has it chosen, got {um.get('all')} shown {um.get('shown')}")
check("/level" in heard and "RAN /effort" not in heard and facts("unseen-sent").get("text") == "",
      f"Enter then sends the words as written and never runs Claude Code's unseen choice, got {heard}")
sent_at = max((i for i, k in enumerate(keys) if k == "\\r"), default=-1)
check(keys.count("s") >= 1 and "".join(keys).count("see @R") == 1, f"they are typed once and sent with Enter alone, never typed again: {''.join(keys)[-120:]!r}")
ln = facts("lines")
check(ln.get("line") == "one\ntwo" and "one" in heard and "two" in heard and "\\\\" in keys, f"a new line in the box is a new line in Claude Code (a backslash and Enter), got its line {ln.get('line')!r}")
sm = facts("shell-mode")
check(sm.get("shows") is True and sm.get("held") == "!ls" and sm.get("line") == "!ls", f"Claude Code's shell mode keeps the box, and its line reads as written, got shows {sm.get('shows')} line {sm.get('line')!r}")
lg = facts("long")
check(lg.get("unheld") is True and lg.get("held") == "" and lg.get("line") == "", f"words too long to type a key at a time are not typed as written, got unheld {lg.get('unheld')} line {lg.get('line')!r}")
check("x" * 400 in heard, "and arrive whole when sent")
left = facts("left")
check(left.get("kind") == "shell" and left.get("text") == "" and left.get("line") == prompt,
      f"when a command from the list ends Claude Code, the box is left empty at the shell's prompt, never filled with what the shell wrote, got {left.get('kind')!r} {left.get('text')!r} (the last words taken: {left.get('lastAdopt')} at {left.get('now')})")
log = [l for l in (work / "app.log").read_text().splitlines() if l.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: at a shell's prompt Tab finishes a name, lists what the words could mean, works mid-line and leaves the shell's line empty; with Claude Code in front the words are typed into it as written, its own lists of commands and files show as the box's menu above the box, which stays where it is, their keys go to it, a press on a row takes it, and what it takes is read back")
PYEOF
