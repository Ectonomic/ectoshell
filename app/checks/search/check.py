# Reads what the steps in steps.json saved (see ../search.sh) and fails unless the search and the hover card are right.
import json, sys, pathlib
work = pathlib.Path(sys.argv[1])
failures = []
def check(ok, what):
    if not ok: failures.append(what)
def read(name):
    try: return json.loads((work / f"{name}.json").read_text())
    except Exception as e:
        failures.append(f"{name}: nothing was saved ({e})"); return {}
def heads(facts): return [r["head"] for r in facts.get("rows", []) if "head" in r]
def labels(facts, group):
    """The rows under one heading."""
    out, on = [], False
    for r in facts.get("rows", []):
        if "head" in r: on = r["head"] == group
        elif on: out.append(r)
    return out

check(read("closed").get("shown") is False, "the search must not be open until it is asked for")
check(read("card-closed").get("shown") is False, "the hover card must not show with no pointer on the row")

# The open search, with nothing typed.
o = read("open")
check(o.get("shown") is True, "opening the search must show it")
check(heads(o) == ["Shells", "Commands you have run", "Panels"], f"the groups, in the mock's order, must be Shells, Commands you have run, Panels; got {heads(o)}")
s = labels(o, "Shells")
check(len(s) == 1 and s[0]["key"] == "shell:1" and s[0]["label"].strip() != "", f"the window's one shell must be listed by its name, got {s}")
check(s and s[0]["word"] == "Working" and s[0]["right"] == "This desktop", f"the shell must show its status as the rail does, got {s}")
check(o.get("hot") == "shell:1", f"the first row must be the chosen one, got {o.get('hot')!r}")
commands = {r["label"]: r for r in labels(o, "Commands you have run")}
for want in ("sleep 3071", "sleep 3072"):
    check(want in commands and commands[want]["right"].endswith(" ago"), f"the command {want!r} the shell is running must be listed with when it began, got {sorted(commands)}")
check("ls" in commands, f"a command Claude reported must be listed, got {sorted(commands)}")
check(commands.get("ls", {}).get("right") == "", "a command with no time known must show none")
check([r["key"] for r in labels(o, "Panels")] == ["panel:processes", "panel:changes", "panel:usage"], f"the panels in the column must be listed, and the Usage panel the person can add, got {[r['key'] for r in labels(o, 'Panels')]}")
check(all(r.get("hit", "") == "" for r in o.get("rows", []) if "head" not in r), "with nothing typed no letters are marked")

# Moving.
def item_keys(facts): return [r["key"] for r in facts.get("rows", []) if "head" not in r]
order = item_keys(o)
check(read("down1").get("hot") == order[1], f"Down must move to the next row, got {read('down1').get('hot')!r} and wanted {order[1]!r}")
check(read("down2").get("hot") == order[2], f"Down again must move one more, got {read('down2').get('hot')!r}")
check(read("up1").get("hot") == order[1], f"Up must move back, got {read('up1').get('hot')!r}")
check(read("wrap").get("hot") == order[-1], f"Up from the first row must wrap to the last, got {read('wrap').get('hot')!r}")

# Typing.
t = read("typed")
check(t.get("query") == "3072", "the typed letters must be the query")
check(heads(t) == ["Commands you have run"], f"a group with nothing in it must not be drawn, got {heads(t)}")
rows = labels(t, "Commands you have run")
check([r["label"] for r in rows] == ["sleep 3072"] and rows[0]["hit"] == "3072", f"typing 3072 must leave the one command that holds it, with the letters marked, got {rows}")
check(t.get("hot") == "command:sleep 3072", f"the one row must be chosen, got {t.get('hot')!r}")
check(read("none").get("rows") == [], "letters nothing holds must leave no rows")
p = read("panel")
check(heads(p) == ["Panels"] and [(r["label"], r["hit"]) for r in labels(p, "Panels")] == [("Processes", "Proc")], f"typing in capitals must match a panel in any case and mark what matched, got {p.get('rows')}")
e = read("escaped")
check(e.get("shown") is False and e.get("query") == "", "Escape must close the search and clear what was typed")

# Going.
c = read("command")
check(c.get("shown") is False, "going to a command must close the search")
check(c.get("writing") == "sleep 3072", f"going to a command must put its text in the writing box, got {c.get('writing')!r}")
screen = lambda n: (work / n).read_text() if (work / n).exists() else None
check(screen("screen-before.txt") is not None and screen("screen-before.txt") == screen("screen-after.txt"), "going to a command must not run it: the terminal's screen changed")
check(read("to-processes").get("panel") == "processes" and read("to-processes").get("shown") is False, "going to a panel must open it and close the search")
check(read("to-changes").get("panel") == "changes", f"going to the Changes panel must open it, got {read('to-changes').get('panel')!r}")
g = read("to-session")
check(g.get("shown") is False and (g.get("writingFocus") is True or g.get("termFocus") is True),
      f"going to the shell must put the keyboard where that shell takes it (its writing box when that shows, else its terminal), got box {g.get('writingFocus')!r} terminal {g.get('termFocus')!r}")

# The hover card.
check(read("card-early").get("shown") is False, "the card must wait for the pointer to rest")
w = read("card-work")
check(w.get("shown") is True and w.get("word") == "Working" and w.get("since", "").startswith("for "), f"the card must show the shell's state and for how long, got {w.get('word')!r} {w.get('since')!r}")
check(w.get("name", "").strip() != "", "the card must name the shell")
check(w.get("request") is None, "a shell that waits for nothing shows no request")
check([(t["subject"], t["state"]) for t in w.get("tasks", [])] == [("Cut the reel to 15 seconds", "done"), ("Press it in the browser at 558 wide", "now"), ("Write the alt text", "todo")], f"the tasks must show by name, one in hand, got {w.get('tasks')}")
check(w.get("agents") == [{"kind": "Explore", "asked": "Find where the label is styled"}], f"the subagent at work must show, got {w.get('agents')}")
facts = dict((k, v) for k, v in w.get("facts", []))
check("ectoshell-check" in facts.get("Folder", ""), f"the card's folder must be the shell's real folder, got {facts.get('Folder')!r}")
check(facts.get("Panels") == "Processes, Changes", f"the card must name the open panels, got {facts.get('Panels')!r}")
check(facts.get("Started", "").endswith(" ago"), f"the card must say when the shell began, got {facts.get('Started')!r}")
check("Desktop" not in facts and "Commits" not in facts, "a fact the window does not know must be left out")
check(read("card-left").get("shown") is False, "the card must go when the pointer leaves")
a = read("card-waiting")
check(a.get("shown") is True and a.get("word") == "Waiting on you", f"the card must show a shell that waits on the person, got {a.get('word')!r}")
check(a.get("request") == {"who": "Bash command", "what": "cargo test --release -p harbor --test renders", "mono": True}, f"the card must show what it waits for, got {a.get('request')}")

log = [l for l in (work / "app.log").read_text().splitlines() if l.strip()]
check(not log, "the app printed messages: " + " | ".join(log[:4]))
if failures:
    print("FAILED\n - " + "\n - ".join(failures)); sys.exit(1)
print("ok: the search lists the shell, its commands and the panels, narrows as you type with the letters marked, moves, and goes to a command (placed in the writing box, not run), a panel and the shell; the hover card shows the shell's state, request, tasks with their subagent and facts")
