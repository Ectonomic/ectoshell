#!/usr/bin/python3 -I
# Presses real keys and the real pointer on the check's own desktop (kwin_wayland --virtual) for browser_keys.sh: KWin's own
# keyboard and pointer, through KWin's EIS interface with libei, as in file_drop/drag.py. KWin first puts the window at the
# desktop's top left corner. The plan (argument 2, JSON) is a list of actions; after each the driver says it is done
# ("at-N" in the check's folder) and waits for the app to say it has written its facts ("facts-N.json") and made ready
# for the next ("go-N"; "go-start" before the first). An action:
#   {"press": "ctrl+shift+t"}         a chord: the keys go down in order and up in reverse
#   {"type": "example.com"}           plain keys, one after another
#   {"click": [x, y], "button": "middle", "hold": "ctrl"}   a press and release at a place in the window, keys held
#   {"move": [x, y]}                  the pointer to a place in the window
#   {"raise": true}                   the window to the front, with the keyboard
# A place is [x, y] in the window, or [name, dx, dy] from the top left corner of a place the app's last facts name ("where":
# "page", "term"). Argument 1: the check's folder.
import ctypes, json, pathlib, select, sys, time
import dbus

work, plan = pathlib.Path(sys.argv[1]), json.loads(pathlib.Path(sys.argv[2]).read_text())
bus = dbus.SessionBus()

def wait_for(path, seconds=60):
    end = time.time() + seconds
    while not path.exists():
        if time.time() > end: raise SystemExit(f"driver.py: {path.name} never came")
        time.sleep(0.05)
    time.sleep(0.1)

wait_for(work / "go-start")
scripting = dbus.Interface(bus.get_object("org.kde.KWin", "/Scripting"), "org.kde.kwin.Scripting")
def kwin_script(name, text):
    (work / f"{name}.js").write_text(text)
    number = scripting.loadScript(str(work / f"{name}.js"), name, signature="ss")
    dbus.Interface(bus.get_object("org.kde.KWin", f"/Scripting/Script{number}"), "org.kde.kwin.Script").run()
    time.sleep(0.5)
    scripting.unloadScript(name)
kwin_script("place", "for (const w of workspace.windowList()) if (w.normalWindow) "
                     "w.frameGeometry = {x: 0, y: 0, width: w.frameGeometry.width, height: w.frameGeometry.height};")

KEYBOARD, ABSOLUTE, BUTTON = 1 << 2, 1 << 1, 1 << 5
lib = ctypes.CDLL("libei.so.1")
vp = ctypes.c_void_p
for name, result, args in [("ei_new_sender", vp, [vp]), ("ei_configure_name", None, [vp, ctypes.c_char_p]),
        ("ei_setup_backend_fd", ctypes.c_int, [vp, ctypes.c_int]), ("ei_dispatch", None, [vp]), ("ei_get_event", vp, [vp]),
        ("ei_event_get_type", ctypes.c_int, [vp]), ("ei_event_unref", vp, [vp]), ("ei_get_fd", ctypes.c_int, [vp]),
        ("ei_event_get_seat", vp, [vp]), ("ei_event_get_device", vp, [vp]), ("ei_device_ref", vp, [vp]),
        ("ei_device_has_capability", ctypes.c_int, [vp, ctypes.c_uint]), ("ei_device_start_emulating", None, [vp, ctypes.c_uint32]),
        ("ei_device_pointer_motion_absolute", None, [vp, ctypes.c_double, ctypes.c_double]),
        ("ei_device_button_button", None, [vp, ctypes.c_uint32, ctypes.c_int]),
        ("ei_device_keyboard_key", None, [vp, ctypes.c_uint32, ctypes.c_int]), ("ei_device_frame", None, [vp, ctypes.c_uint64])]:
    function = getattr(lib, name); function.restype = result; function.argtypes = args
eis = dbus.Interface(bus.get_object("org.kde.KWin", "/org/kde/KWin/EIS/RemoteDesktop"), "org.kde.KWin.EIS.RemoteDesktop")
# (KWin's own numbers here, those of the desktop portal: 1 the keyboard, 2 the pointer with its buttons.)
fd, _cookie = eis.connectToEIS(dbus.Int32(1 | 2))
ei = lib.ei_new_sender(None)
lib.ei_configure_name(ei, b"browser_keys check")
lib.ei_setup_backend_fd(ei, fd.take())
pointer = keyboard = None
end = time.time() + 15
while time.time() < end and (pointer is None or keyboard is None):
    select.select([lib.ei_get_fd(ei)], [], [], 0.2)
    lib.ei_dispatch(ei)
    while (event := lib.ei_get_event(ei)):
        kind = lib.ei_event_get_type(event)
        if kind == 3:
            bind = lib.ei_seat_bind_capabilities; bind.restype = None
            bind(vp(lib.ei_event_get_seat(event)), ctypes.c_uint(KEYBOARD), ctypes.c_uint(ABSOLUTE), ctypes.c_uint(BUTTON), vp(None))
        elif kind == 8:
            device = lib.ei_event_get_device(event)
            if pointer is None and lib.ei_device_has_capability(device, ABSOLUTE) and lib.ei_device_has_capability(device, BUTTON):
                pointer = lib.ei_device_ref(device); lib.ei_device_start_emulating(pointer, 1)
            if keyboard is None and lib.ei_device_has_capability(device, KEYBOARD):
                keyboard = lib.ei_device_ref(device); lib.ei_device_start_emulating(keyboard, 1)
        lib.ei_event_unref(event)
if pointer is None or keyboard is None: raise SystemExit("driver.py: KWin gave no pointer or keyboard")

# Linux's key numbers (linux/input-event-codes.h).
CODES = {"esc": 1, "minus": 12, "equal": 13, "backspace": 14, "tab": 15, "enter": 28, "ctrl": 29, "shift": 42, "alt": 56, "space": 57,
         "dot": 52, "slash": 53, "semicolon": 39, "f11": 87, "f12": 88, "home": 102, "up": 103, "pageup": 104, "left": 105,
         "right": 106, "end": 107, "down": 108, "pagedown": 109, "delete": 111}
CODES.update({str(n): 1 + n for n in range(1, 10)}); CODES["0"] = 11
CODES.update({f"f{n}": 58 + n for n in range(1, 11)})
for row, first in (("qwertyuiop", 16), ("asdfghjkl", 30), ("zxcvbnm", 44)):
    CODES.update({letter: first + n for n, letter in enumerate(row)})
CODES["comma"] = 51
TYPED = {".": "dot", "/": "slash", "-": "minus", " ": "space", ":": "shift+semicolon", "=": "equal", "?": "shift+slash", ",": "comma"}

def frame(device): lib.ei_device_frame(device, int(time.monotonic() * 1e6)); lib.ei_dispatch(ei)
def key(name, down): lib.ei_device_keyboard_key(keyboard, CODES[name], 1 if down else 0); frame(keyboard); time.sleep(0.03)
def chord(spec):
    names = spec.split("+")
    for name in names: key(name, True)
    time.sleep(0.04)
    for name in reversed(names): key(name, False)
    time.sleep(0.05)
def move(x, y): lib.ei_device_pointer_motion_absolute(pointer, x, y); frame(pointer); time.sleep(0.02)
BUTTONS = {"left": 0x110, "right": 0x111, "middle": 0x112}

facts = json.loads((work / "facts-ready.json").read_text())
where = dict(facts.get("where") or {})
def place(spot):
    # [x, y] in the window, or [name, dx, dy]: that far from the top left corner of a place the facts name (or named
    # last, when the last facts have no such place: the press then shows what went wrong, and the run goes on).
    if isinstance(spot[0], str):
        x, y = where[spot[0]][:2]
        return x + spot[1], y + spot[2]
    return spot
for n, action in enumerate(plan):
    if "press" in action:
        chord(action["press"])
    elif "type" in action:
        for letter in action["type"]:
            chord(TYPED.get(letter, "shift+" + letter.lower() if letter.isupper() else letter))
    elif "raise" in action:
        # The shell's window to the front with the keyboard (a window the app opened, such as the web inspector's, has
        # taken both): the window whose title starts with the app's name.
        kwin_script("raise", "for (const w of workspace.windowList()) if (w.normalWindow && w.caption.startsWith('Ectoshell')) "
                             "workspace.activeWindow = w;")
    elif "move" in action:
        x, y = place(action["move"]); move(x, y)
    elif "click" in action:
        x, y = place(action["click"])
        move(x - 3, y); move(x, y); time.sleep(0.15)
        held = action.get("hold", "").split("+") if action.get("hold") else []
        for name in held: key(name, True)
        lib.ei_device_button_button(pointer, BUTTONS[action.get("button", "left")], 1); frame(pointer); time.sleep(0.08)
        lib.ei_device_button_button(pointer, BUTTONS[action.get("button", "left")], 0); frame(pointer); time.sleep(0.05)
        for name in reversed(held): key(name, False)
    (work / f"at-{n}").write_text("")
    wait_for(work / f"go-{n}")
    facts = json.loads((work / f"facts-{n}.json").read_text())
    where.update({k: v for k, v in (facts.get("where") or {}).items() if v})
