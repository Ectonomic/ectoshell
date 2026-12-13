#!/usr/bin/env bash
# Check: what Claude Code's hooks say reaches the window, and the person's answer to a request for permission
# goes back to Claude Code. A stand-in posts a turn's events from inside the app's own terminal, using the
# address and token that terminal was given, so the launcher, the listener and the window are all in the path.
# Shows no window and uses no Claude Code. Needs the release build and python3.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../target/release/ectoshell
[ -x "$app" ] || { echo "build first: cargo build --release -p ectoshell"; exit 2; }
work=$(mktemp -d "${TMPDIR:-/tmp}/ectoshell-check.XXXXXX")
trap '[ -n "${KEEP:-}" ] && cp "$work"/*.png "$KEEP"/ 2>/dev/null; rm -rf "$work"' EXIT
sed "s|POST|$here/claude_hooks/post_turn.py|g; s|OUT|$work|g" "$here/claude_hooks/steps.json" > "$work/steps.json"
(cd "$work" && QT_FORCE_STDERR_LOGGING=1 ECTO_HIDE_WINDOW=1 ECTO_SCRIPT="$work/steps.json" timeout 120 "$app" > "$work/app.log" 2>&1) || true
python3 -I - "$work" <<'PY'
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def state(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e: failures.append(f"{name}: no state was written ({e})"); return {}
o = state("opened")
check(o.get("status") == "idle", f"a Claude Code that has only opened must show as idle, got {o.get('status')!r}")
check(o.get("model") == "Opus" and o.get("context") == 86, f"the status line's model and context must reach the window, got {o.get('model')!r} {o.get('context')!r}")
w = state("working")
check(w.get("status") == "working", f"after a prompt the status must be working, got {w.get('status')}")
check((w.get("tasksDone"), w.get("tasksTotal")) == (1, 3), f"one of three tasks done, got {w.get('tasksDone')} of {w.get('tasksTotal')}")
check(w.get("task") == "Press it in the browser at 558 wide", f"the task in hand, got {w.get('task')!r}")
check(w.get("agentsRunning") == 1, f"one subagent running, got {w.get('agentsRunning')}")
g = state("agents")
sub = (g.get("agents") or [{}])[0]
story = g.get("story") or {}
check(story.get("told") is True and story.get("shown") == [["said", "I'll search the stylesheets for the button."],
          ["tool", "Grep", "Grep reel-play", True, False, "site/assets/css/site.css:212:.reel-play small {", 0], ["tool", "Read", "Read site.css", False, False, "", 0]] and story.get("toolUses") == 2,
      f"the subagent's view tells its own words and what its tools gave back, from the transcript kept beside the session's, got {story}")
check(g.get("picked") == "g1" and sub.get("asked") == "Find where the label is styled" and sub.get("running") is True, f"the subagent must show by what it was asked, and be the one picked, got {sub.get('asked')!r} {g.get('picked')!r}")
check([(s["tool"], s["done"]) for s in sub.get("steps", [])] == [("Grep", True), ("Read", False)], f"its tools must show as steps, the last one still running, got {sub.get('steps')}")
a = state("waiting")
check(a.get("status") == "waiting" and a.get("requestId", 0) > 0, f"a request must wait on the person, got {a.get('status')} id {a.get('requestId')}")
check(a.get("requestWhat") == "cargo test --release -p harbor --test renders", f"the command asked about, got {a.get('requestWhat')!r}")
check(a.get("requestRule") == "Bash(cargo test:*)", f"the rule offered, got {a.get('requestRule')!r}")
answer = (work / "answer.txt").read_text() if (work / "answer.txt").exists() else ""
check(a.get("requestOptions") == ["Don't ask again for Bash(cargo test:*)", "Always allow access to /work/site from this project", "Switch to auto mode"],
      f"the card must offer every change Claude Code offers with the request, got {a.get('requestOptions')}")
flat = answer.replace("\n", "").replace(" ", "")
check('"behavior":"allow"' in flat and '"ruleContent":"cargotest:*"' in flat and '"mode":"auto"' in flat and "addDirectories" not in flat,
      "allowing with two changes ticked must send allow with those two back, and not the one left unticked")
check(flat.find('"ruleContent"') < flat.find('"mode":"auto"'), "the ticked changes go back in the order they were offered")
d = state("answered")
check(d.get("status") == "working" and d.get("requestId") == 0, f"once answered the request is gone, got {d.get('status')} id {d.get('requestId')}")
denied = (work / "denied.txt").read_text().replace("\n", "") if (work / "denied.txt").exists() else ""
check('"behavior": "deny"' in denied and "use the debug build" in denied, "denying with words must send deny and the words back")
check(state("done").get("status") == "done", "after Stop the status must be done")
q = state("question")
check(q.get("requestKind") == "question", f"Claude's questions must show as a question, got {q.get('requestKind')!r}")
asked = (work / "questions.txt").read_text().replace("\n", "") if (work / "questions.txt").exists() else ""
check("QUESTIONS allow" in asked and '"Over the page"' in asked and '"Music, Voice"' in asked, "the picked choices must go back as the answers, several joined with commas")
check(state("plan").get("requestKind") == "plan", "a plan to approve must show as a plan")
planned = (work / "plan.txt").read_text() if (work / "plan.txt").exists() else ""
check("PLAN deny cut it to ten seconds first" in planned, "sending a plan back must carry the person's words")
c = state("changes")
files = {f["path"].split("/site/")[-1]: f for f in c.get("turn", [])}
check(sorted(files) == ["assets/css/site.css", "index.html", "notes.txt"], f"the three edited files must show for this turn, got {sorted(files)}")
page = files.get("index.html", {})
check((page.get("added"), page.get("removed")) == (1, 1), "the page must show one line in and one out")
kinds = [(l["kind"], l["old"], l["new"]) for l in page.get("lines", [])]
check(kinds == [("same", 2, 2), ("same", 3, 3), ("del", 4, 0), ("add", 0, 4), ("same", 5, 5), ("same", 6, 6)], f"the changed line must show with two neighbors on each side and real line numbers, got {kinds}")
check(files.get("notes.txt", {}).get("created") is True, "a file Claude wrote new must show as new")
check(c.get("news") is True and c.get("panel") != "changes", "the Changes tab must be marked, and must not take the column")
check(state("changes-seen").get("news") is False, "opening the Changes panel must clear its mark")
log = [l for l in (work / "app.log").read_text().splitlines() if l.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the status line's model and context and a turn's status, tasks and a subagent's work reach the window; permission, questions and a plan are answered from it; edited files show before and after")
PY
