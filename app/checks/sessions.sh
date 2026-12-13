#!/usr/bin/env bash
# Check: more than one shell in a window. A second shell starts in the folder of the one showing and is the one
# showing; the rail lists both; each keeps its own terminal and its own Claude Code state; a press on a row shows that
# shell; a message one shell's Claude sends the other by name shows on the other's row, marked until it is shown with
# the window in front; Ctrl Page Down and Up go round; closing a shell at its prompt from its row removes it at once;
# closing one with a program running asks on the row first and ends the program on the second press, and moving the
# pointer away lets go; a shell whose program ends leaves the window; the window stays when its last shell ends, showing a note and a button that starts a shell (a real press on it does; the plus does too). Shows no
# window and uses no Claude Code. A person's real pointer and keys are not used: the steps do what the row's button and
# the shortcuts do (see TestDriver.qml). Needs the release build and python3. Set KEEP=<folder> to keep the window's
# pictures.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$work"/*.png "$KEEP"/ 2>/dev/null; }; rm -rf "$work"' EXIT
sed "s|POST|$here/claude_hooks/post_turn.py|g; s|OUT|$work|g" "$here/sessions/steps.json" > "$work/steps.json"
(cd "$work" && QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PY'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def facts(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: nothing was written ({e})"); return {}
def text(name):
    path = work / f"{name}.txt"
    return path.read_text() if path.exists() else ""
def rows(f): return f.get("shells", [])
def listed(f): return [(s.get("name"), s.get("on")) for s in rows(f)]

one = facts("one")
check(one.get("rows") == 1 and one.get("at") == 0, f"a window opens with one shell, got {one.get('rows')} at {one.get('at')}")
two = facts("two")
s = two.get("sessions", [])
check(two.get("rows") == 2 and two.get("at") == 1, f"a new shell joins the rail and is the one showing, got {two.get('rows')} rows at {two.get('at')}")
check(len(s) == 2 and s[1].get("folder", "").endswith("/site"), f"a new shell starts in the folder of the one that was showing, got {s[1].get('folder') if len(s) > 1 else None!r}")
check(len(s) == 2 and (s[0].get("shown"), s[1].get("shown")) == (False, True), "the window shows one shell at a time")
check([r.get("on") for r in rows(two)] == [False, True], f"the rail marks the one showing, got {[r.get('on') for r in rows(two)]}")
w = facts("working").get("sessions", [])
check(len(w) == 2 and (w[0].get("status"), w[1].get("status")) == ("none", "working"), f"Claude Code's state stays with its own shell, got {[x.get('status') for x in w]}")

sent = facts("sent")
r = rows(sent)
check([x.get("name") for x in r] == ["Alpha", "Beta"], f"each shell goes by the name Claude Code gives it, got {[x.get('name') for x in r]}")
m = (r[1].get("message") if len(r) > 1 else None) or {}
check((m.get("from"), m.get("fresh")) == ("Alpha", True) and m.get("text", "").startswith("The reel"),
      f"a message one shell's Claude sends the other by name shows on the other's row, marked as new, got {m}")
check(not (r and r[0].get("message")), "the sender's own row shows no message")
front = rows(facts("front"))
check(len(front) == 2 and (front[1].get("message") or {}).get("fresh") is True,
      "the window in front is not enough to clear the mark: the shell must be the one showing")
shown = rows(facts("shown"))
sm = (shown[1].get("message") or {}) if len(shown) > 1 else {}
check(sm.get("fresh") is False and sm.get("text", "").startswith("The reel"), f"showing the shell with the window in front clears the mark and keeps the message, got {sm}")

check(facts("back").get("at") == 0, "a press on a shell's row shows that shell")
check("first-42" in text("first"), "what is typed goes to the shell showing")
check("first-42" not in text("second") and "posted a turn at work" in text("second"), "each shell keeps its own terminal")
check(facts("round-next").get("at") == 0 and facts("round-prev").get("at") == 1,
      "Ctrl Page Down from the last shell must go round to the first, and Ctrl Page Up from the first round to the last, got "
      f"{facts('round-next').get('at')} and {facts('round-prev').get('at')}")
three = facts("three")
check(three.get("rows") == 3 and three.get("at") == 2, f"a third shell joins at the end and shows, got {three.get('rows')} at {three.get('at')}")
cp = facts("closed-prompt")
check(cp.get("rows") == 2 and [x.get("name") for x in rows(cp)] == ["Alpha", "Beta"], f"closing a shell at its prompt from its row removes it at once, got {listed(cp)}")
check(cp.get("at") in (0, 1) and sum(1 for x in rows(cp) if x.get("on")) == 1, f"one shell is left showing after a close, got {listed(cp)}")

run = facts("running")
check(run.get("sessions", [{}])[0].get("program") == "sleep", f"the shell shows the program running in it, got {run.get('sessions', [{}])[0].get('program')!r}")
ask = facts("asks")
a = rows(ask)[0] if rows(ask) else {}
check(ask.get("rows") == 2 and a.get("confirming") is True and a.get("closeWord") == "End sleep?", f"the first press on the close button of a shell with a program running asks, and does not close, got rows {ask.get('rows')} {a.get('confirming')} {a.get('closeWord')!r}")
r = rows(ask)
check(len(r) == 2 and r[1].get("y") == r[0].get("y") + r[0].get("height") + 4, f"the rows follow each other with the mock's 4 pixels between, with nothing between them when the first has no subagents, got {[(x.get('y'), x.get('height')) for x in r]}")
check(rows(facts("let-go"))[0].get("confirming") is False and facts("let-go").get("rows") == 2, "moving the pointer away lets go of the question")
done = facts("closed-running")
check(done.get("rows") == 1 and [x.get("name") for x in rows(done)] == ["Beta"], f"the second press ends the program and closes the shell, got {listed(done)}")
import os
def running(words):
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try: cmd = open(f"/proc/{pid}/cmdline", "rb").read().split(b"\0")
        except OSError: continue
        if cmd[:2] == [b"sleep", words.encode()]: return True
    return False
check(not running("301"), "the program the shell was running (sleep 301) is still running after the shell was closed")

left = facts("left")
check(facts("before-exit").get("rows") == 2, "a new shell joined before the exit")
check(left.get("rows") == 1 and left.get("at") == 0 and [x.get("on") for x in rows(left)] == [True] and [x.get("name") for x in rows(left)] == ["Beta"],
      f"a shell whose program ends leaves the window to the one that is left, got {listed(left)}")
last = facts("last-ended")
alive = (work / "alive.txt").read_text() if (work / "alive.txt").exists() else ""
check(last.get("rows") == 0, f"when the last shell's program ends the window stays, with no shell in it, got {last.get('rows')} rows")
empty = facts("empty")
place = empty.get("place") or [0, 0, 0, 0]
check(empty.get("shown") is True and empty.get("shells") == 0, f"with no shell the place of the shells shows its own note and button, got {empty}")
check("No shell" in (empty.get("note") or "") and empty.get("button") == "New shell", f"the note says there is no shell and the button names a new one, got {empty.get('note')!r} and {empty.get('button')!r}")
check(0 < place[0] and place[0] + place[2] <= empty.get("size", [0, 0])[0] and 0 < place[1] and place[1] + place[3] <= empty.get("size", [0, 0])[1], f"the button is inside the window, got {place} in {empty.get('size')}")
check(facts("pressed").get("rows") == 1, f"a real press on the button starts a shell, got {facts('pressed').get('rows')} rows")
check(facts("ended-again").get("rows") == 0, f"the new shell ends like the first and leaves the window with none, got {facts('ended-again').get('rows')} rows")
check(facts("added").get("rows") == 1 and "NEW-SHELL-HERE" in alive,
      f"and a shell added from the plus takes commands, got {facts('added').get('rows')} rows and the screen {alive.strip().splitlines()[-2:]}")
log = [l for l in (work / "app.log").read_text().splitlines() if l.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: a window holds several shells, each with its own terminal and Claude Code state; a new one starts in the showing one's folder; a message between shells shows on the row until the shell is shown; Ctrl Page Down and Up go round; a close at the prompt is at once and with a program running asks first; a shell whose program ends leaves, and the window stays when the last one ends, with a note and a button that starts a shell (a real press on it does)")
PY
