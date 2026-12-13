# Writes the column check's steps (a list the test driver runs, see TestDriver.qml) to the file named in argv[1].
# argv: out-file, work folder, client path, pages folder, http port. `STILL=1` writes the short run for a desktop
# that has turned animations off.
import json, os, sys
out_file, work, client, pages, port = sys.argv[1:6]
steps = []
def add(step, wait=None):
    if wait is not None: step["wait"] = wait
    steps.append(step)
def wait(ms): add({"wait": ms})
def facts(name): add({"columnFacts": f"{work}/{name}.json"})
def move(x, y=20, w=60): add({"colPointer": [0, x, y]}, w)
def press(x, y=20, w=60): add({"colPointer": [1, x, y]}, w)
def release(x, y=20, w=60): add({"colPointer": [2, x, y]}, w)
def click(x, y=20): move(x, y); press(x, y); release(x, y, 150)
def run(command, over):
    add({"draft": command}); add({"send": True}); add({"waitFor": over, "timeout": 30000}); wait(900)
def client_step(name): run(f"python3 -I {client} {name} {pages}", f"CLIENT {name} over")
def props(name, names): add({"panelProps": [f"{work}/{name}.json", names]})
PAGE = ["address", "title", "editing", "fieldText", "chosen", "refused", "went"]
ENTER, ESCAPE = 0x01000004, 0x01000000
def address(text, name=None):
    # A press on the address field, then the keys of a person typing into it, through the real window.
    click(310, 60); wait(300)
    if name: props(name + "-pressed", PAGE)
    add({"panelHostType": text}, 300)
    if name: props(name + "-typed", PAGE)

if os.environ.get("STILL"):
    wait(2000)
    add({"set": {"columnOpen": False}}, 0); facts("still-folded-now"); wait(400); facts("still-folded")
    add({"set": {"columnOpen": True}}, 0); facts("still-open-now"); wait(400); facts("still-open")
    add({"quit": True})
    json.dump(steps, open(out_file, "w"))
    sys.exit(0)

wait(2000)
facts("start")
client_step("open")
wait(1200)
facts("opened")

# Each tab shows its close mark under the pointer and on the open one; closing the open one shows its neighbor.
move("tab:media"); wait(250); facts("hover"); add({"grab": f"{work}/tabs-hover.png"})
click("close:chart"); wait(400); facts("closed-chart")
click("close:media"); wait(400); facts("closed-media")
click("tab:browser"); wait(300)
click("close:browser"); wait(500); facts("closed-browser")
# A closed panel that is not showing closes without taking the column from the one that is.
click("tab:processes"); click("close:processes"); wait(400); facts("closed-processes")
# Each comes back when it has something new: a page opened, a command started.
client_step("browser"); facts("browser-back")
run("sleep 8", "sleep 8"); wait(800); facts("processes-by-command")
click("close:processes"); wait(300); facts("processes-closed-again")
# Or when it is asked for by name, from the search.
add({"search": {"open": True, "type": "Processes"}}, 400); add({"search": {"go": True}}, 600); facts("processes-by-search")
click("close:changes"); wait(300); facts("closed-changes")
client_step("edit"); wait(500); facts("changes-back")
client_step("all"); wait(500); facts("all-back")

# The address field: a press selects the whole address, Enter goes there, Escape puts the page's own back.
click("tab:browser"); wait(500)
props("page-first", PAGE)
address(f"localhost:{port}/b.html", "http")
add({"grab": f"{work}/address-editing.png"})
add({"panelKey": [ENTER, 0, "\r"]}, 2500); props("http-went", PAGE); facts("http-went-column")
# The person is on another page than the one Claude opened; Claude opens its page again and gets it.
client_step("browser"); wait(1500); props("claude-again", PAGE); facts("claude-again-column")
address("example.test/c.html")
add({"panelKey": [ENTER, 0, "\r"]}, 3000); props("https-went", PAGE)
address("no address here")
add({"panelKey": [ENTER, 0, "\r"]}, 400); props("refused", PAGE)
add({"grab": f"{work}/address-refused.png"})
add({"panelKey": [ESCAPE, 0, ""]}, 300); props("escaped", PAGE)
address("half of a")
add({"panelKey": [ESCAPE, 0, ""]}, 300); props("escaped-again", PAGE)
# The page itself: a link, back and forward, a button and a field that takes typing.
address(f"file://{pages}/a.html")
add({"panelKey": [ENTER, 0, "\r"]}, 2000); props("page-a", PAGE)
click(170, 115); wait(300); add({"panelHostType": "hello world"}, 500); props("typed", PAGE)
click(60, 241); wait(400); props("pressed", PAGE)
click(60, 190); wait(1500); props("linked", PAGE)
click(20, 60); wait(1500); props("back", PAGE)
click(50, 60); wait(1500); props("forward", PAGE)

# The Media panel's cursor: the plain arrow over a picture that fits, an open hand over one larger than its frame,
# a closed hand while it is dragged.
click("tab:media"); wait(600)
add({"mediaFacts": f"{work}/media-fits.json"})
add({"mediaZoom": 4}, 400); move(250, 250); wait(200)
add({"mediaFacts": f"{work}/media-zoomed.json"})
press(250, 250); move(220, 220); move(180, 180); move(140, 140, 200)
add({"mediaFacts": f"{work}/media-dragged.json"})
release(140, 140); wait(200)
add({"mediaZoom": 0}, 300); add({"mediaFacts": f"{work}/media-fitted.json"})

# Tabs are dragged along the bar, and the others make room.
press("tab:media"); move("tab:media-8"); move("tab:media-60"); move("tab:browser-10", 20, 300)
facts("dragging"); add({"grab": f"{work}/tabs-drag.png"})
release("tab:browser-10"); wait(500); facts("dropped")
press("tab:processes"); move("tab:processes+8"); move("tab:chart"); move("tab:chart+30", 20, 300)
release("tab:chart+30"); wait(500); facts("dropped-right")
click("close:browser"); wait(300); client_step("browser"); wait(400); facts("order-holds")

# The seam between the terminal and the column.
move("seam", 300); wait(150); facts("seam-hover")
press("seam", 300)
for dx in (-40, -100, -200): move(f"seam{dx}", 300)
facts("seam-mid"); add({"grab": f"{work}/column-wide.png"})
release("seam-200", 300); wait(300); facts("seam-wider")
press("seam", 300)
for dx in (-300, -600, -900): move(f"seam{dx}", 300)
release("seam-900", 300); wait(300); facts("seam-most")
press("seam", 300)
for dx in (300, 600, 900): move(f"seam+{dx}", 300)
release("seam+900", 300); wait(300); facts("seam-least")
for _ in range(2): press("seam", 300); release("seam", 300)
wait(400); facts("seam-double")
add({"resize": [1000, 700]}, 500); facts("narrow-window"); add({"resize": [1440, 900]}, 500); facts("wide-window")
# The window is made narrower and wider again in many small steps, with the window widened to its least width at once as a
# desktop does; the app must print nothing (a least width bound to the column's width, which comes from the window's, once
# made Qt print "Binding loop detected for property width" while a window was dragged).
add({"clampWindow": True}, 100)
for w in (1400, 1300, 1200, 1150, 1100, 1050, 1000, 1100, 1200, 1300, 1440):
    add({"resize": [w, 900]}, 150)
add({"clampWindow": False}, 100)
add({"resize": [1640, 900]}, 500); facts("wider-window"); add({"resize": [1440, 900]}, 500); facts("window-back")

# The column furls and unfurls: read at two moments on the way.
add({"set": {"columnOpen": False}}, 30); facts("furl-a"); wait(30); facts("furl-b"); wait(600); facts("furled")
add({"set": {"columnOpen": True}}, 30); facts("unfurl-a"); wait(30); facts("unfurl-b"); wait(600); facts("unfurled")

# Close every tab: the last one leaves the column open and empty, and it is still empty after a fold and back.
for key in ("processes", "media", "browser", "changes", "chart"):
    click(f"close:{key}", 20); wait(250)
wait(600); facts("all-closed")
add({"set": {"columnOpen": False}}, 600); add({"set": {"columnOpen": True}}, 600); facts("reopened-empty")
add({"quit": True})
json.dump(steps, open(out_file, "w"))
