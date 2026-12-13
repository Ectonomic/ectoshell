# Writes the steps of tab_focus.sh, and the pictures its Media panel shows. Usage: steps.py <work folder>
import json, os, struct, sys, zlib
work = sys.argv[1]
# A file with a name nothing else on the machine starts with, in the folder the shell runs in: Tab completes it.
os.makedirs(work + "/folder", exist_ok=True)
open(work + "/folder/tab-focus-unique-file.txt", "w").close()
def png(path, width, height, shade):
    row = b"\x00" + bytes(shade) * width
    chunk = lambda kind, data: struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(row * height)) + chunk(b"IEND", b""))
png(work + "/one.png", 800, 500, (40, 110, 200))
png(work + "/two.png", 900, 600, (200, 110, 40))
F6, TAB, BACKTAB, SPACE, ENTER, ESC = 0x01000035, 0x01000001, 0x01000002, 0x20, 0x01000004, 0x01000000
CTRL, SHIFT = 0x04000000, 0x02000000
steps = []
def add(step, wait=0):
    if wait: step["wait"] = wait
    steps.append(step)
def key(k, mods=0, text="", wait=150): add({"winKey": [k, mods, text]}, wait)
def state(name): add({"stateFacts": f"{work}/{name}.json"})
def focus(name, window="main"): add({"focusFacts": {"file": f"{work}/{name}.json", "window": window}})
def walk(name, window="main", direction="Tab"): add({"tabWalk": {"file": f"{work}/{name}.json", "window": window, "key": direction}})
def to_titlebar(mods=0):
    # From the shell the region key goes to the column and then to the title bar.
    add({"takeFocus": True}, 150); key(F6, mods); key(F6, mods)

add({"wait": 2500})
# --- The order of the regions, with the keyboard beginning in the writing box.
state("r0"); focus("r0-focus")
for i in range(1, 6):
    key(F6); state(f"fwd{i}")
add({"takeFocus": True}, 150)
for i in range(1, 6):
    key(F6, SHIFT); state(f"back{i}")
# With the column folded it is left out of the way round.
add({"takeFocus": True}, 150)
add({"set": {"columnOpen": False}}, 600)
key(F6); state("folded1"); key(F6); state("folded2"); key(F6); state("folded3")
add({"set": {"columnOpen": True}}, 600)
add({"takeFocus": True}, 150)
# --- Tab in the writing box stays in the writing box; F6 and Escape.
add({"draft": "ls tab-focus-un"}, 200)
key(TAB, 0, "\t", 300); focus("box-tab")
key(BACKTAB, SHIFT, "", 300); focus("box-backtab")
key(F6); focus("to-column"); state("to-column-s")
key(ESC); focus("escaped"); state("escaped-s")
add({"draft": ""}, 150)
# --- The walks, panel by panel.
add({"addPanel": "media"}, 400)
add({"mediaAdd": [work + "/one.png", "picture"]}, 300)
add({"mediaAdd": [work + "/two.png", "picture"]}, 600)
add({"addPanel": "changes"}, 400)
add({"addPanel": "chart"}, 1500)
for panel in ("processes", "media", "changes", "chart"):
    add({"showPanel": panel}, 700)
    to_titlebar(); state(f"state-{panel}"); walk(f"walk-{panel}")
# Back to front: the same way through, Shift+Tab.
add({"showPanel": "processes"}, 600)
to_titlebar(); walk("walk-back", "main", "Backtab")
# --- While a command runs: the terminal has the keys and the session bar says so.
add({"showPanel": "processes"}, 300)
add({"takeFocus": True}, 200)
add({"draft": "sleep 8"}, 200); add({"send": True}, 2200)
to_titlebar(CTRL); walk("walk-running")
add({"takeFocus": True}, 200)
key(0x43, CTRL, "\x03", 800)
# --- Space and Enter press what has the keyboard.
to_titlebar()
add({"tabUntil": {"file": f"{work}/until-column.json", "label": "Fold the side panels"}})
key(SPACE, 0, " ", 700); state("space-fold")
key(ENTER, 0, "\r", 700); state("enter-unfold")
add({"tabUntil": {"file": f"{work}/until-tab.json", "label": "Changes"}})
key(ENTER, 0, "\r", 600); state("enter-tab")
add({"takeFocus": True}, 200)
add({"draft": "echo tabbed-run"}, 200)
to_titlebar()
add({"tabUntil": {"file": f"{work}/until-run.json", "label": "Run"}})
key(SPACE, 0, " ", 900); add({"dump": f"{work}/after-run.txt"}); focus("after-run")
# --- The ring: shown for the keyboard, not after a press of the pointer.
add({"takeFocus": True}, 200)
add({"tipOn": ["Fold the side panels", "main", "press"]}, 700); state("pressed"); focus("after-press")
add({"set": {"columnOpen": True}}, 500)
to_titlebar()
add({"tabUntil": {"file": f"{work}/until-ring.json", "label": "Fold the side panels"}})
focus("ring-by-key")
add({"focusAs": {"reason": "mouse"}}, 100); focus("ring-by-mouse")
add({"focusAs": {"reason": "tab"}}, 100); focus("ring-by-tab-again")
# --- Tab in the terminal stays in the terminal, and F6 is the program's while one runs.
add({"takeFocus": True}, 200)
add({"draft": "cat -A"}, 200); add({"send": True}, 1500)
focus("terminal")
key(TAB, 0, "\t", 300); focus("terminal-tab")
key(F6, 0, "", 300); focus("terminal-f6"); state("terminal-f6-s")
key(ENTER, 0, "\r", 500)
add({"dump": f"{work}/terminal.txt"})
key(F6, CTRL, "", 300); state("terminal-ctrl-f6-s"); focus("terminal-ctrl-f6")
key(ESC, 0, "", 300); focus("terminal-escaped")
key(0x44, CTRL, "\x04", 600)
add({"quit": True})
json.dump(steps, open(work + "/steps.json", "w"), indent=1)

# The settings window's own run.
steps = []
add({"wait": 2500})
add({"settings": "open"}, 500)
focus("settings-start", "settings")
walk("walk-settings", "settings")
walk("walk-settings-back", "settings", "Backtab")
add({"settings": "open"}, 300)
# Space turns a tick; arrows and Space choose along a segmented choice.
add({"tabUntil": {"file": f"{work}/until-tick.json", "label": "Show commands as blocks", "window": "settings"}})
add({"settingsFacts": f"{work}/tick-before.json"})
add({"settingsKey": [SPACE, 0, " "]}, 300); add({"settingsFacts": f"{work}/tick-space.json"})
add({"settingsKey": [ENTER, 0, "\r"]}, 300); add({"settingsFacts": f"{work}/tick-enter.json"})
add({"tabUntil": {"file": f"{work}/until-seg.json", "label": "Move the cursor", "window": "settings"}})
add({"settingsKey": [0x01000014, 0, ""]}, 200); add({"focusFacts": {"file": f"{work}/seg-right.json", "window": "settings"}})
add({"settingsKey": [SPACE, 0, " "]}, 300); add({"settingsFacts": f"{work}/seg-space.json"})
add({"settingsKey": [0x01000012, 0, ""]}, 200); add({"focusFacts": {"file": f"{work}/seg-left.json", "window": "settings"}})
# Tab goes round inside the settings: the main window's keyboard is not moved.
add({"focusFacts": {"file": f"{work}/main-during-settings.json", "window": "main"}})
add({"settings": "close"}, 300)
# --- A menu holds Tab.
add({"takeFocus": True}, 200)
add({"menuRows": [[{"key": "a", "name": "First"}, {"key": "b", "name": "Second"}, {"key": "c", "name": "Third"}], {}]}, 400)
state("menu-open")
add({"menuKey": [TAB, 0, ""]}, 200); state("menu-tab"); focus("menu-tab-focus")
add({"menuKey": [BACKTAB, SHIFT, ""]}, 200); state("menu-backtab")
add({"menuKey": [ESC, 0, ""]}, 300); state("menu-closed")
add({"quit": True})
json.dump(steps, open(work + "/steps-settings.json", "w"), indent=1)

# --- Pictures the terminal shows in a row under the lines that read them (the stand-in of pictures_term.sh prints them).
steps = []
add({"wait": 2000})
add({"draft": "python3 -I " + os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "pictures_term", "stand_in.py") + " " + work}, 200)
add({"send": True})
add({"waitFor": "STAGE A done", "timeout": 30000})
add({"wait": 2500})
to_titlebar(CTRL); walk("walk-pictures")
add({"quit": True})
json.dump(steps, open(work + "/steps-pictures.json", "w"), indent=1)
