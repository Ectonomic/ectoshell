#!/usr/bin/env bash
# Check: the writing box stands in for the program's own prompt, and is the one place to type while it is live. At a
# shell's prompt the box carries the prompt's words and the terminal does not draw that line; what was sent comes
# back with the arrows; the secondary button opens a menu in the box and in the terminal. While a program has the
# terminal the box stays in its place grayed out, and the terminal takes the keys. With Claude Code in front (a stand-in named "claude"
# that draws its prompt box) the box carries its mark and the line under it and those rows are not drawn; when it
# draws a menu of its own in the prompt's place the box is grayed out and the terminal takes the keys. Shows no window and
# uses no Claude Code. Needs the release build and python3. Set KEEP=<folder> to keep the window's pictures.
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
sed "s|STANDIN|$here/prompt_box/claude|g; s|OUT|$work|g" "$here/prompt_box/steps.json" > "$work/steps.json"
# A shell with none of the person's own setup, so its prompt is the shell's plain one, and a home folder of the
# check's own holding a history file: the person's own history is never read by a check.
mkdir "$work/home"
printf '%s\n' '#1794600000' 'git status' 'make test' 'git log --oneline' 'ls' > "$work/home/.bash_history"
cp "$work/home/.bash_history" "$work/history.before"
# (Shortcut protection ticked: the box's Ctrl+C is checked with it on.)
printf '[Rail]\nguard=true\n' > "$work/settings.ini"
(cd "$work" && HOME="$work/home" ECTO_SETTINGS_FILE="$work/settings.ini" QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_PROGRAM="bash --norc --noprofile" ECTO_SCRIPT="$work/steps.json" timeout 90 "$app" > "$work/app.log" 2>&1) || true
sleep 1
python3 -I - "$work" <<'PYEOF'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
# A check's commands are not the person's: the shell must not have written them into its history file.
kept = (work / "home/.bash_history").read_text()
check(kept == (work / "history.before").read_text(), f"what a check types into a shell never reaches the shell's history file, got {kept.splitlines()[-3:]}")
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
s = facts("shell")
screen = [l.rstrip() for l in (work / "shell.txt").read_text().split("\n") if l.strip()] if (work / "shell.txt").exists() else [""]
check(s.get("shows") is True and s.get("prefix") == screen[-1] and screen[-1].endswith("$"), f"at the shell's prompt the box carries the prompt's words as the shell wrote them ({screen[-1]!r}), got {s.get('prefix')!r}")
check(s.get("tailKind") == "shell" and s.get("tailFound") is True and s.get("tailRow") == 0, f"the prompt's line is found and left undrawn, got {s.get('tailKind')!r} row {s.get('tailRow')}")
def undrawn_from(f, label):
    painted, row = f.get("painted") or [], f.get("tailRow", -1)
    check(row >= 0 and len(painted) > row and all(top == -1 for top in painted[row:]) and all(top >= 0 for top in painted[:row]),
          f"{label}: the rows from the prompt down must be left undrawn and the rows above drawn, got row {row} and {painted[max(0, row - 2):row + 3]}")
undrawn_from(s, "at the shell's prompt")
check(s.get("takesKeys") is False, "while the box shows, a press on the terminal takes no keys")
check(abs(s.get("termHeight", 0) - (s.get("boxTop", 0) - 40 + s.get("tailHeight", 0))) < 1.5 and s.get("tailHeight") == 22,
      f"the terminal reaches under the box by the prompt's height, so no empty band is left: terminal {s.get('termHeight')} box top {s.get('boxTop')} prompt {s.get('tailHeight')}")
ran = (work / "ran.txt").read_text() if (work / "ran.txt").exists() else ""
check("first-42" in ran and "second" in ran, "what is sent from the box runs in the shell")
r = facts("ran")
check(r.get("tailRow", -1) > 0 and r.get("prefix") == s.get("prefix"), f"after commands the new prompt is the one left undrawn, got row {r.get('tailRow')}")
check(r.get("historyCount") == 6 and r.get("history") == ["git status", "make test", "git log --oneline", "ls", "echo first-$((6*7))", "echo second"],
      f"the box's history is the shell's own, from its file with the times left out, then what was sent since, got {r.get('history')}")
check([facts(n).get("text") for n in ("up1", "up2", "up3", "down")] == ["echo second", "echo first-$((6*7))", "ls", ""],
      f"Up goes back through it, newest first, into the shell's own history, and Down returns to the empty line: {[facts(n).get('text') for n in ('up1', 'up2', 'up3', 'down')]}")
check([facts(n).get("text") for n in ("git1", "git2")] == ["git log --oneline", "git status"], f"with words written first, Up goes only through what starts with them, got {[facts(n).get('text') for n in ('git1', 'git2')]}")
check(facts("suggest").get("suggestion") == "make test" and facts("taken").get("text") == "make test", f"what is written is finished in gray from the history, and the Right arrow takes it, got {facts('suggest').get('suggestion')!r} then {facts('taken').get('text')!r}")
check([(facts(n).get("text"), facts(n).get("searching")) for n in ("search1", "search2")] == [("git status", True), ("git status", True)] or
      [facts(n).get("text") for n in ("search1", "search2")] == ["git status", "git status"],
      f"Ctrl R looks back for the words written, got {[facts(n).get('text') for n in ('search1', 'search2')]}")
# (Shortcut protection is on at first: see shortcut_guard.sh for what it does and for the keys with it off.)
check(facts("ctrlc").get("text") != "" and str(facts("ctrlc").get("guardHint", "")).startswith("Press Ctrl C again"), f"Ctrl+C keeps a draft and says a second press interrupts, got {facts('ctrlc').get('text')!r} with {facts('ctrlc').get('guardHint')!r}")
m = facts("menu-box")
check(m.get("height", 0) > 60 and m.get("popup") is True and all(abs(a - b) < 1 for a, b in zip(m.get("place", [0, 0]), m.get("asked", [9, 9]))),
      f"the box's menu, asked for near the window's foot, is a pop-up window of its own with its whole height, placed where it was asked for (not pushed inside the window), got its top at {m.get('place')} and {m.get('height')} tall in {m.get('room')}")
check(m.get("open") is True and [(i["key"], i["off"]) for i in m.get("items", [])][:2] == [("cut", True), ("copy", True)] and ("all", False) in [(i["key"], i["off"]) for i in m.get("items", [])],
      f"the box's menu offers cut, copy, paste and select all, the first two off with nothing selected, got {m.get('items')}")
check(facts("selected").get("selected") is True and facts("menu-closed").get("open") is False, "choosing Select all selects the words and closes the menu")
t = facts("menu-term")
check(t.get("open") is True and [(i["key"], i["off"]) for i in t.get("items", [])] == [("copy", True), ("paste", False)], f"the terminal's menu offers copy (off with nothing selected) and paste, got {t.get('items')}")
b = facts("busy")
check(all(top >= 0 for top in b.get("painted") or [-1]), "while a program has the terminal every row is drawn")
fade = facts("fade") if (work / "fade.json").exists() else []
between = [round(v, 3) for v in fade if 0.31 < v < 0.99]
check(len(set(between)) >= 3 and fade and abs(fade[-1] - 0.3) < 0.01 and all(a >= b - 1e-6 for a, b in zip(fade, fade[1:])),
      f"the box fades to its rest through strengths in between, never back up, and does not jump there, got {[round(v, 2) for v in fade]}")
check(b.get("there") is True and abs(b.get("dim", 1) - 0.3) < 0.01, f"while a program has the terminal the box stays where it is, grayed out, got there {b.get('there')} at {b.get('dim')}")
check(abs(b.get("boxTop", 0) - s.get("boxTop", -1)) < 1.5 and abs(b.get("termHeight", 0) - (b.get("boxTop", 0) - 40)) < 1.5,
      f"the grayed box keeps its place and the terminal ends above it, got box top {b.get('boxTop')} (live: {s.get('boxTop')}) and terminal {b.get('termHeight')}")
check(b.get("typing") is False and b.get("termKeys") is True, f"a grayed box does not have the keyboard, the terminal has, got box {b.get('typing')} terminal {b.get('termKeys')}")
check(b.get("shows") is False and b.get("takesKeys") is True and b.get("tailFound") is False, f"while a program has the terminal the box is not live and the terminal takes the keys, got {b}")
c = facts("claude")
check(c.get("shows") is True and c.get("prefix") == "❯" and c.get("footer") == "⏸ manual mode on", f"with Claude Code in front the box carries its mark and the line under its prompt, got {c.get('prefix')!r} {c.get('footer')!r}")
undrawn_from(c, "with Claude Code's prompt box")
check(c.get("tailKind") == "claude" and c.get("tailRow") == 2 and c.get("tailHeight") == 4 * 22, f"Claude Code's prompt box is left undrawn from its upper rule down, got row {c.get('tailRow')} height {c.get('tailHeight')}")
heard = (work / "heard.txt").read_text().splitlines() if (work / "heard.txt").exists() else []
check(heard[:2] == ["hello there", "menu"], f"what is sent from the box reaches Claude Code, got {heard}")
o = facts("own-menu")
check(o.get("there") is True and abs(o.get("dim", 1) - 0.3) < 0.01, f"when Claude Code draws a menu of its own the box stays, grayed out, got there {o.get('there')} at {o.get('dim')}")
check(facts("back").get("dim") == 1, f"and is at full strength again when Claude Code's prompt is back, got {facts('back').get('dim')}")
check(o.get("shows") is False and o.get("takesKeys") is True, f"when Claude Code draws a menu of its own where its prompt was, the box is not live and the terminal takes the keys, got {o}")
check("KEY" in heard, "a key pressed then goes to Claude Code's own menu")
check(facts("back").get("shows") is True, "and the box is live again when Claude Code's prompt is back")
log = [l for l in (work / "app.log").read_text().splitlines() if l.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the box carries the shell's prompt and Claude Code's, their own prompt rows are not drawn, the box is the one place to type while it shows, what was sent comes back with the arrows, and the menus open")
PYEOF
