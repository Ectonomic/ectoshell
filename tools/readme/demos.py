#!/usr/bin/env python3
# Writes the steps of one of the README's animated pictures, for the app's test driver (the steps are listed at the
# top of app/ectoshell/qml/TestDriver.qml). Usage: demos.py <name> <frames folder> <site folder>
# The steps type with real key events into the real window, point with real pointer events, wait on Claude Code's
# own status, and record the window's pictures while they go on.
import json, sys

name, frames, site = sys.argv[1:4]
out = []
def step(**s): out.append(s)

RETURN = 16777220
ESCAPE = 16777216
SHIFT = 0x02000000
CTRL = 0x04000000

def key(code, mods=0, text="", wait=60):
    step(winKey=[code, mods, text], wait=wait)

def type_(words, every=38):
    for c in words:
        if c == "\n":
            key(RETURN, SHIFT, "\r", every)
        elif c.isalpha():
            key(ord(c.upper()), SHIFT if c.isupper() else 0, c, every)
        else:
            key(ord(c), 0, c, every)

def enter(wait=200):
    key(RETURN, 0, "\r", wait)

pointer = [720, 450]
def glide(x, y, ms=420):
    # The pointer moves there in small steps, as a hand moves it.
    n = max(4, ms // 30)
    x0, y0 = pointer
    for i in range(1, n + 1):
        t = i / n
        t = t * t * (3 - 2 * t)
        step(pointerIn=["main", 0, round(x0 + (x - x0) * t), round(y0 + (y - y0) * t)], wait=30)
    pointer[:] = [x, y]

def click(x, y, wait=300):
    glide(x, y)
    step(pointerIn=["main", 1, x, y], wait=90)
    step(pointerIn=["main", 2, x, y], wait=wait)

def record(every=90):
    step(record={"dir": frames, "everyMs": every}, wait=100)

def stop():
    step(record=False, wait=300)

def start_claude():
    type_("claude")
    enter(400)
    claude_ready()
    step(wait=700)

def ask(words, every=24):
    type_(words, every)
    step(wait=400)
    enter(300)

def claude_ready():
    # Claude Code started and waiting for words: its status is idle once its hooks have said so.
    step(waitStatus="idle", timeout=40000, wait=600)

step(wait=1800)
step(scheme="dark", wait=400)

if name == "hero":
    # Claude Code in the terminal: a prompt from the writing box, a permission card in the box, the edit in Changes.
    record()
    step(wait=900)
    type_("claude")
    enter(400)
    claude_ready()
    step(wait=800)
    type_("The Order button on the home page should say Order for pickup. Keep the label on one line.", 30)
    step(wait=500)
    enter(300)
    # The first request is held on screen and answered with Enter from the box; any that follow (Claude may make one
    # edit or several) are answered as they come.
    step(waitStatus="waiting", timeout=90000, wait=2600)
    enter(300)
    step(answerUntilDone=120000, save=frames + "/../hero-answers", wait=1500)
    step(showPanel="changes", wait=3500)
    stop()
elif name == "shell":
    # A plain shell: each command a block, a failed one tinted with its exit code, a server in the Processes panel.
    record()
    step(wait=700)
    for command, after in [("ls assets/media", 900), ("git log --oneline", 900), ("cat notes.txt", 1200)]:
        type_(command, 45)
        enter(after)
    type_("python3 -m http.server 8080", 40)
    enter(2500)
    step(showPanel="processes", wait=2500)
    step(dumpFacts=frames + "/../shell-facts.json", wait=200)
    stop()
elif name == "media":
    record()
    step(wait=600)
    start_claude()
    ask("Show me assets/media/hero.jpg and assets/media/tour.mp4 with your Ectoshell media tool.")
    step(waitStatus="done", timeout=120000, wait=2500)
    # The picture in the panel's strip (a window that is not shown draws no video frame, so the stage shows the picture).
    click(941, 810, wait=3000)
    stop()
elif name == "browser":
    record()
    step(wait=600)
    start_claude()
    ask("Open http://127.0.0.1:8765/ in the Browser panel, press the Order button, then on the order page set Cardamom buns to 6 and the name to Sam. Do not place the order.")
    step(waitStatus="done", timeout=180000, wait=3000)
    stop()
elif name == "chart":
    record()
    step(wait=600)
    start_claude()
    ask("Chart sales.csv with your Ectoshell chart tool: how many of each item sold on each day, one line per item.")
    step(waitStatus="done", timeout=150000, wait=3500)
    stop()
elif name == "agents":
    record()
    step(wait=600)
    start_claude()
    ask("Start two subagents at the same time: one reviews index.html for accessibility, the other reviews assets/css/site.css for layout problems. Then sum up in three lines.")
    step(waitFor="Agent", timeout=60000, wait=14000)
    step(pickAgent=0, wait=6000)
    step(pickAgent=-1, wait=300)
    step(waitStatus="done", timeout=240000, wait=3000)
    stop()
elif name == "warm":
    # Start Claude Code once in the site's folder so it trusts the folder, then end it. (Recorded only to look at.)
    record(500)
    type_("claude")
    enter(6000)
    key(16777237, 0, "", 600)
    enter(6000)
    type_("/exit")
    enter(3000)
    stop()
else:
    sys.exit("no such picture: " + name)

step(quit=True)
print(json.dumps(out))
