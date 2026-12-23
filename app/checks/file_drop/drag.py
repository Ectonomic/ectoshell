#!/usr/bin/python3 -I
# Drags files onto the app in file_drop.sh, as a person does, on the check's own desktop (kwin_wayland --virtual): a real
# drag from another program's window (source.qml), with a real pointer that KWin moves and presses (input sent through
# KWin's EIS interface with libei, the way remote desktop tools send it), so the drop reaches the app the way one from a
# file manager does. For each round of rounds.json it waits for the app's facts ("ready-NAME.json"), drags what the round
# offers onto the round's place in the app, holds it there and says so ("over-NAME"), waits for the app's facts while it
# is held ("hover-NAME.json"), lets go, and says so ("done-NAME"). What each drop took (a copy or a move) is written into
# drag.json. Arguments: the check's folder, the qml program, source.qml.
import ctypes, json, os, pathlib, select, subprocess, sys, time
import dbus

work, qml, source = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
rounds = json.loads((work / "rounds.json").read_text())
SOURCE_AT, APP_AT = (0, 0), (240, 0)

def wait_for(path, seconds=40):
    end = time.time() + seconds
    while not path.exists():
        if time.time() > end: raise SystemExit(f"drag.py: {path.name} never came")
        time.sleep(0.1)
    time.sleep(0.2)

# KWin puts the two windows side by side, at places the drags can aim at.
bus = dbus.SessionBus()
scripting = dbus.Interface(bus.get_object("org.kde.KWin", "/Scripting"), "org.kde.kwin.Scripting")
(work / "place.js").write_text("""
for (const w of workspace.windowList()) {
    if (w.caption == "drag source") w.frameGeometry = {x: %d, y: %d, width: 200, height: 200};
    else if (w.normalWindow) w.frameGeometry = {x: %d, y: %d, width: w.frameGeometry.width, height: w.frameGeometry.height};
}""" % (*SOURCE_AT, *APP_AT))
def place(n):
    name = f"place{n}"
    number = scripting.loadScript(str(work / "place.js"), name, signature="ss")
    dbus.Interface(bus.get_object("org.kde.KWin", f"/Scripting/Script{number}"), "org.kde.kwin.Script").run()
    time.sleep(0.5)
    scripting.unloadScript(name, signature="s")

# A pointer of KWin's own, through EIS (libei's constants: a pointer that moves to a point, and buttons).
ABSOLUTE, BUTTON = 1 << 1, 1 << 5
lib = ctypes.CDLL("libei.so.1")
vp = ctypes.c_void_p
for name, result, args in [("ei_new_sender", vp, [vp]), ("ei_configure_name", None, [vp, ctypes.c_char_p]),
        ("ei_setup_backend_fd", ctypes.c_int, [vp, ctypes.c_int]), ("ei_dispatch", None, [vp]), ("ei_get_event", vp, [vp]),
        ("ei_event_get_type", ctypes.c_int, [vp]), ("ei_event_unref", vp, [vp]), ("ei_get_fd", ctypes.c_int, [vp]),
        ("ei_event_get_seat", vp, [vp]), ("ei_event_get_device", vp, [vp]), ("ei_device_ref", vp, [vp]),
        ("ei_device_has_capability", ctypes.c_int, [vp, ctypes.c_uint]), ("ei_device_start_emulating", None, [vp, ctypes.c_uint32]),
        ("ei_device_pointer_motion_absolute", None, [vp, ctypes.c_double, ctypes.c_double]),
        ("ei_device_button_button", None, [vp, ctypes.c_uint32, ctypes.c_int]), ("ei_device_frame", None, [vp, ctypes.c_uint64])]:
    function = getattr(lib, name); function.restype = result; function.argtypes = args
eis = dbus.Interface(bus.get_object("org.kde.KWin", "/org/kde/KWin/EIS/RemoteDesktop"), "org.kde.KWin.EIS.RemoteDesktop")
fd, _cookie = eis.connectToEIS(dbus.Int32(ABSOLUTE | BUTTON))
ei = lib.ei_new_sender(None)
lib.ei_configure_name(ei, b"file_drop check")
lib.ei_setup_backend_fd(ei, fd.take())
pointer, end = None, time.time() + 15
while time.time() < end and pointer is None:
    select.select([lib.ei_get_fd(ei)], [], [], 0.2)
    lib.ei_dispatch(ei)
    while (event := lib.ei_get_event(ei)):
        kind = lib.ei_event_get_type(event)
        if kind == 3:  # a seat: take its pointer and buttons
            bind = lib.ei_seat_bind_capabilities; bind.restype = None
            bind(vp(lib.ei_event_get_seat(event)), ctypes.c_uint(ABSOLUTE), ctypes.c_uint(BUTTON), vp(None))
        elif kind == 8:  # a device that may now be used
            device = lib.ei_event_get_device(event)
            if lib.ei_device_has_capability(device, ABSOLUTE) and lib.ei_device_has_capability(device, BUTTON):
                pointer = lib.ei_device_ref(device)
                lib.ei_device_start_emulating(pointer, 1)
        lib.ei_event_unref(event)
if pointer is None: raise SystemExit("drag.py: KWin gave no pointer")
def frame(): lib.ei_device_frame(pointer, int(time.monotonic() * 1e6)); lib.ei_dispatch(ei)
def move(x, y): lib.ei_device_pointer_motion_absolute(pointer, x, y); frame(); time.sleep(0.025)
def button(down): lib.ei_device_button_button(pointer, 0x110, 1 if down else 0); frame(); time.sleep(0.15)

results = {}
for n, r in enumerate(rounds):
    name = r["name"]
    wait_for(work / f"ready-{name}.json")
    facts = json.loads((work / f"ready-{name}.json").read_text())
    if r["offer"][0] == "uris":
        given = "\r\n".join(pathlib.Path(p).as_uri() for p in r["offer"][1]) + "\r\n"
    else:
        given = r["offer"][1]
    log = open(work / f"source-{name}.log", "w")
    dragger = subprocess.Popen([qml, source, "--", r["offer"][0], given], stdout=log, stderr=subprocess.STDOUT)
    time.sleep(1.5)
    place(n)
    x, y, w, h = facts[r["onto"]]
    goal = (APP_AT[0] + x + w / 2, APP_AT[1] + y + h / 2)
    start = (SOURCE_AT[0] + 100, SOURCE_AT[1] + 100)
    move(*start); time.sleep(0.3); button(True)
    for k in range(1, 41):
        move(start[0] + (goal[0] - start[0]) * k / 40, start[1] + (goal[1] - start[1]) * k / 40)
    move(goal[0] + 2, goal[1]); move(*goal)
    (work / f"over-{name}").write_text("")
    wait_for(work / f"hover-{name}.json")
    button(False)
    time.sleep(1)
    (work / f"done-{name}").write_text("")
    dragger.terminate()
    dragger.wait(5)
    log.close()
    said = [line.split()[2] for line in (work / f"source-{name}.log").read_text().splitlines() if line.startswith("qml: FINISHED")]
    results[name] = {"took": said, "goal": goal}
(work / "drag.json").write_text(json.dumps(results))
