# Writes the steps of panel_keys.sh. Usage: steps.py <folder for the pictures> <steps file>
# The window starts on a Browser panel (keys.html). Every move of the column's showing panel is made by a real press on a
# tab, a tool call of Claude's, the plus's menu or a tab's close mark, and every key goes to the real window.
import json, struct, sys, zlib
folder, out = sys.argv[1:3]
def png(path, width, height, shade):
    row = b"\x00" + bytes(shade) * width
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(row * height)) + chunk(b"IEND", b""))
png(f"{folder}/one.png", 400, 300, (40, 110, 200))
png(f"{folder}/two.png", 300, 400, (200, 110, 40))
LEFT, RIGHT = 0x01000012, 0x01000014
steps = []
def add(step, wait=0):
    if wait: step["wait"] = wait
    steps.append(step)
def look(name):
    # Which panel shows and where the keyboard is, what the Media panel shows, and what the Browser page has been given.
    add({"columnFacts": f"OUT/{name}-column.json"})
    add({"mediaPointFacts": f"OUT/{name}-media.json"})
    add({"panelProps": [f"OUT/{name}-page.json", ["title"]]})
def key(letter, wait=400): add({"winKey": [ord(letter.upper()), 0, letter]}, wait)
def arrow(k, wait=400): add({"winKey": [k, 0, ""]}, wait)
def press(spec, wait=500):
    add({"colPointer": [0, spec, 20]}, 60); add({"colPointer": [1, spec, 20]}, 60); add({"colPointer": [2, spec, 20]}, wait)
add({"wait": 3500})
# The page has the keyboard (a press on it), and takes a key while it shows.
add({"hostPointer": [0, 150, 300]}, 100); add({"hostPointer": [1, 150, 300]}, 60); add({"hostPointer": [2, 150, 300]}, 400)
key("a")
look("page")
# Claude shows two pictures (media_show): the Media tab comes forward, and the keyboard with it.
add({"tool": ["media_show", {"path": f"{folder}/one.png"}]}, 600)
add({"tool": ["media_show", {"path": f"{folder}/two.png"}]}, 900)
look("shown")
arrow(LEFT)
look("left")
# A press on the Browser tab gives the page the keyboard; and a press on the Media tab gives it back to the Media panel.
press("tab:browser", 700)
look("to-browser")
key("b")
look("browser-key")
press("tab:media", 700)
look("to-media")
arrow(RIGHT)
look("right")
# The Media tab is closed while it shows: the Browser page takes the keyboard.
press("close:media", 900)
look("closed-media")
key("c")
look("closed-media-key")
# A panel that takes no keys: the keyboard goes to the shell, and stays there when the Media panel comes forward again.
press("tab:processes", 700)
look("to-processes")
add({"tool": ["media_show", {"path": f"{folder}/one.png"}]}, 900)
look("shell-then-media")
key("d")
look("shell-key")
# The page has the keyboard again, and a panel is added from the plus's menu: the Chart panel's page takes it.
press("tab:browser", 700)
add({"hostPointer": [0, 150, 300]}, 100); add({"hostPointer": [1, 150, 300]}, 60); add({"hostPointer": [2, 150, 300]}, 400)
look("page-again")
add({"addPanel": "chart"}, 3500)
look("chart-added")
key("e")
look("chart-key")
add({"quit": True})
json.dump(steps, open(out, "w"), indent=1)
