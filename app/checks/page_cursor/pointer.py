#!/usr/bin/python3 -I
# Moves a real pointer over the Browser panel in page_cursor.sh, on the check's own desktop (kwin_wayland --virtual): KWin's own
# pointer, moved and pressed through KWin's EIS interface with libei, as in file_drop/drag.py. KWin first puts the window at the
# desktop's top left corner. Round 1: the middle of each of the page's sixteen areas, then a place in the shells' list beside
# the page, the seam at the column's edge, the panel's pointer button, and the page's middle while pointing; after each it says where it is ("at-1-N") and waits for the app's facts
# ("cur-1-N.json"). Then it presses the page's link, which opens the page again in a new tab, and says so ("opened"). Round 2:
# the sixteen areas in that tab. Argument: the check's folder.
import ctypes, json, pathlib, select, sys, time
import dbus

work = pathlib.Path(sys.argv[1])
bus = dbus.SessionBus()

def wait_for(path, seconds=60):
    end = time.time() + seconds
    while not path.exists():
        if time.time() > end: raise SystemExit(f"pointer.py: {path.name} never came")
        time.sleep(0.1)
    time.sleep(0.2)

wait_for(work / "ready-1.json")
scripting = dbus.Interface(bus.get_object("org.kde.KWin", "/Scripting"), "org.kde.kwin.Scripting")
(work / "place.js").write_text("for (const w of workspace.windowList()) if (w.normalWindow) "
                               "w.frameGeometry = {x: 0, y: 0, width: w.frameGeometry.width, height: w.frameGeometry.height};")
number = scripting.loadScript(str(work / "place.js"), "place", signature="ss")
dbus.Interface(bus.get_object("org.kde.KWin", f"/Scripting/Script{number}"), "org.kde.kwin.Script").run()
time.sleep(0.5)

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
lib.ei_configure_name(ei, b"page_cursor check")
lib.ei_setup_backend_fd(ei, fd.take())
pointer, end = None, time.time() + 15
while time.time() < end and pointer is None:
    select.select([lib.ei_get_fd(ei)], [], [], 0.2)
    lib.ei_dispatch(ei)
    while (event := lib.ei_get_event(ei)):
        kind = lib.ei_event_get_type(event)
        if kind == 3:
            bind = lib.ei_seat_bind_capabilities; bind.restype = None
            bind(vp(lib.ei_event_get_seat(event)), ctypes.c_uint(ABSOLUTE), ctypes.c_uint(BUTTON), vp(None))
        elif kind == 8:
            device = lib.ei_event_get_device(event)
            if lib.ei_device_has_capability(device, ABSOLUTE) and lib.ei_device_has_capability(device, BUTTON):
                pointer = lib.ei_device_ref(device)
                lib.ei_device_start_emulating(pointer, 1)
        lib.ei_event_unref(event)
if pointer is None: raise SystemExit("pointer.py: KWin gave no pointer")
def frame(): lib.ei_device_frame(pointer, int(time.monotonic() * 1e6)); lib.ei_dispatch(ei)
def move(x, y): lib.ei_device_pointer_motion_absolute(pointer, x, y); frame(); time.sleep(0.02)
def button(down): lib.ei_device_button_button(pointer, 0x110, 1 if down else 0); frame(); time.sleep(0.12)

at = [5.0, 5.0]
def go(goal):
    for k in range(1, 16):
        move(at[0] + (goal[0] - at[0]) * k / 15, at[1] + (goal[1] - at[1]) * k / 15)
    at[:] = goal
def areas(facts):
    x, y, w, h = facts["page"]
    return [(x + (i % 4 + 0.5) * w / 4, y + (i // 4 + 0.5) * h / 4) for i in range(16)]

first = json.loads((work / "ready-1.json").read_text())
x, y, w, h = first["page"]
for n, goal in enumerate(areas(first) + [(120, 500), (first["seam"], y + h / 2), tuple(first["pointerButton"]), (x + w / 2, y + h / 2)]):
    go(goal)
    (work / f"at-1-{n}").write_text("")
    wait_for(work / f"cur-1-{n}.json")
go(areas(first)[0]); time.sleep(0.4); button(True); button(False)
(work / "opened").write_text("")
wait_for(work / "ready-2.json")
second = json.loads((work / "ready-2.json").read_text())
for n, goal in enumerate(areas(second)):
    go(goal)
    (work / f"at-2-{n}").write_text("")
    wait_for(work / f"cur-2-{n}.json")
