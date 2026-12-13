# Writes the steps of the check of the button that adds a panel (a list the test driver runs, see TestDriver.qml)
# to the file named in argv[1]. argv: out-file, work folder, the address of a page in a file.
import json, sys
out_file, work, page = sys.argv[1:4]
steps = []
def add(step, wait=None):
    if wait is not None: step["wait"] = wait
    steps.append(step)
def wait(ms): add({"wait": ms})
def facts(name): add({"columnFacts": f"{work}/{name}.json"})
def menu(name): add({"menuFacts": f"{work}/{name}.json"})
def click(x, y=20):
    add({"colPointer": [0, x, y]}, 60); add({"colPointer": [1, x, y]}, 60); add({"colPointer": [2, x, y]}, 250)
def choose(key, then=500): add({"menuChoose": key}, then)
PAGE = ["address", "editing", "fieldText", "blank"]
ENTER = 0x01000004

wait(2000)
add({"set": {"columnOpen": True}}, 600)
facts("start")
# The plus, pressed with the pointer through the real window, opens the menu of the panels there are.
click("add"); menu("menu"); add({"grab": f"{work}/menu.png"})
choose("media"); facts("media"); menu("menu-after")
# By the keyboard: Down three times is the third panel, and Enter opens it.
click("add"); add({"menuKey": 16777237}); add({"menuKey": 16777237}); add({"menuKey": 16777237}); menu("menu-keys"); add({"menuKey": 16777220}, 500); facts("changes")
click("add"); choose("chart", 2500); facts("chart"); add({"chartFacts": f"{work}/chart-page.json"})
# A Browser from the plus has no page: the keyboard is in its address, and an address typed there loads.
click("add"); choose("browser", 2500); facts("browser"); add({"panelProps": [f"{work}/browser-blank.json", PAGE]})
add({"grab": f"{work}/browser-blank.png"})
add({"panelHostType": page}, 300); add({"panelProps": [f"{work}/browser-typed.json", PAGE]})
add({"panelKey": [ENTER, 0, "\r"]}, 2000); add({"panelProps": [f"{work}/browser-went.json", PAGE]}); facts("all")
# A panel that is open is shown, not opened twice.
click("add"); choose("media"); facts("media-again")
# A panel opened empty closes like any other, and the plus brings it back.
click("close:media"); facts("media-closed")
click("tab:changes"); click("close:changes"); facts("changes-closed")
click("add"); choose("changes"); facts("changes-back")
# Usage is added like the rest: the app starts without it.
click("add"); choose("usage"); facts("usage")
add({"quit": True})
json.dump(steps, open(out_file, "w"))
