# Writes the steps of chart_table.sh. Usage: steps.py <work folder>
# A Chart panel added from the plus opens on a table of one empty row (a Name and a Value); the steps press and type in it
# through the window as a person does.
import json, sys
work = sys.argv[1]
TAB, BACKTAB, ENTER, SHIFT = 0x01000001, 0x01000002, 0x01000004, 0x02000000
steps = []
def add(step, wait=0):
    if wait: step["wait"] = wait
    steps.append(step)
def look(name):
    # (Where the cells are and which has the keyboard, then the rows as they stand.)
    add({"chart": {"where": True, "readRows": True}}, 500)
    add({"chartFacts": f"{work}/{name}.json"})
def typing(words):
    for c in words:
        add({"chart": {"key": [ord(c.upper()), 0, c]}}, 60)
def key(k, mods=0, wait=500):
    add({"chart": {"key": [k, mods, ""]}}, wait)
add({"wait": 1500})
add({"addPanel": "chart"}, 3500)
look("start")
add({"chart": {"pressCell": [0, "Name"]}}, 400)
look("name-pressed")
typing("Apples")
look("name-typed")
key(TAB)
look("after-tab")
typing("12")
look("value-typed")
key(TAB)
look("tab-out")
# The new row takes the keyboard.
add({"chart": {"pressCell": ["add", "row"]}}, 900)
look("row-added")
typing("Pears")
key(TAB)
typing("7")
key(ENTER, 0, 900)
look("row-two")
# Shift Tab goes back across the cells.
add({"chart": {"pressCell": [1, "Value"]}}, 400)
key(BACKTAB, SHIFT)
look("shift-tab")
# Enter keeps what was typed and goes to the cell below.
add({"chart": {"pressCell": [0, "Value"]}}, 400)
look("value-pressed")
typing("30")
key(ENTER, 0, 900)
look("enter-down")
add({"chart": {"listMarks": True}}, 400)
look("marks")
# The button that opens the chart in another program: told in the foot when the desktop takes nothing (a check's desktop
# takes it unless it is made to refuse), and the words go when it does.
add({"outsideRefused": True})
add({"chartOpenPress": True}, 400)
add({"chartFacts": f"{work}/open-refused.json"})
add({"outsideRefused": False})
add({"chartOpenPress": True}, 400)
add({"chartFacts": f"{work}/open-taken.json"})
add({"quit": True})
json.dump(steps, open(f"{work}/steps.json", "w"), indent=1)
