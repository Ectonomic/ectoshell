# Writes the steps of chart_cross.sh. Usage: steps.py <work folder>
# A Chart panel added from the plus opens on one row; a second row is added so that the rows have the mark that takes a row
# out. The pointer rests in the second row's Value (the mark shows under it) and two digits and then six are typed there.
import json, sys
work = sys.argv[1]
steps = []
def add(step, wait=0):
    if wait: step["wait"] = wait
    steps.append(step)
def look(name):
    add({"chart": {"where": True, "readRows": True}}, 500)
    add({"chartFacts": f"{work}/{name}.json"})
def typing(words):
    for c in words:
        add({"chart": {"key": [ord(c.upper()), 0, c]}}, 60)
add({"wait": 1500})
add({"addPanel": "chart"}, 3500)
add({"chart": {"where": True}}, 500)
add({"chart": {"pressCell": ["add", "row"]}}, 900)
add({"chart": {"where": True}}, 500)
add({"chart": {"pressCell": [1, "Value"]}}, 400)
add({"chart": {"where": True}}, 500)
add({"chart": {"hoverCell": [1, "Value"]}}, 500)
typing("25")
look("two")
typing("3456")
look("six")
add({"quit": True})
json.dump(steps, open(f"{work}/steps.json", "w"), indent=1)
