"""A stand-in for the desktop's print service (the XDG desktop portal's org.freedesktop.portal.Print), for
page_print_dialog.sh. It runs on the check's own message bus, shows nothing and prints nothing: it answers PreparePrint
the way the file `mode` in its folder says (print, cancel, file, refuse), keeps the PDF that Print is handed, and writes
down every call in calls.json.
usage: portal.py <folder>"""
import json, os, pathlib, sys
import dbus, dbus.service, dbus.mainloop.glib
from gi.repository import GLib

folder = pathlib.Path(sys.argv[1])
calls = []

def note(call):
    calls.append(call)
    (folder / "calls.json").write_text(json.dumps(calls))

class Request(dbus.service.Object):
    @dbus.service.signal("org.freedesktop.portal.Request", signature="ua{sv}")
    def Response(self, response, results):
        pass

class Portal(dbus.service.Object):
    def answer(self, sender, options, response, results):
        path = "/org/freedesktop/portal/desktop/request/%s/%s" % (sender[1:].replace(".", "_"), options.get("handle_token", "t"))
        def later():
            request = Request(self.connection, path)
            request.Response(dbus.UInt32(response), dbus.Dictionary(results, signature="sv"))
            request.remove_from_connection()
            return False
        GLib.timeout_add(300, later)
        return dbus.ObjectPath(path)

    @dbus.service.method("org.freedesktop.portal.Print", in_signature="ssa{sv}a{sv}a{sv}", out_signature="o", sender_keyword="sender")
    def PreparePrint(self, parent, title, settings, setup, options, sender=None):
        mode = (folder / "mode").read_text().strip()
        note({"call": "PreparePrint", "parent": str(parent), "title": str(title), "mode": mode})
        if mode == "cancel":
            return self.answer(sender, options, 1, {})
        chosen = {"orientation": "landscape", "n-copies": "2"}
        if mode == "file":
            chosen["output-uri"] = "file:///somewhere/Kept%20pages/Out.pdf"
        # US Letter turned on its side, in millimeters, as KDE's and GNOME's services say it.
        paper = {"PPDName": "Letter", "Width": dbus.Double(215.9), "Height": dbus.Double(279.4), "Orientation": "landscape"}
        return self.answer(sender, options, 0, {"settings": dbus.Dictionary(chosen, signature="sv"),
                                                "page-setup": dbus.Dictionary(paper, signature="sv"), "token": dbus.UInt32(77)})

    @dbus.service.method("org.freedesktop.portal.Print", in_signature="ssha{sv}", out_signature="o", sender_keyword="sender")
    def Print(self, parent, title, fd, options, sender=None):
        mode = (folder / "mode").read_text().strip()
        with os.fdopen(fd.take(), "rb") as handed:
            data = handed.read()
        name = "printed-%d.pdf" % sum(1 for c in calls if c["call"] == "Print")
        (folder / name).write_bytes(data)
        note({"call": "Print", "title": str(title), "token": int(options.get("token", 0)), "file": name, "bytes": len(data)})
        return self.answer(sender, options, 2 if mode == "refuse" else 0, {})

dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus()
name = dbus.service.BusName("org.freedesktop.portal.Desktop", bus)
portal = Portal(bus, "/org/freedesktop/portal/desktop")
(folder / "ready").write_text("")
GLib.MainLoop().run()
