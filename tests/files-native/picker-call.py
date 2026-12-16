#!/usr/bin/env python3
"""Calls org.karchy.FilePicker (held by picker.qml) as karchy-files-portal
does, and checks the answers. Prints PASS/FAIL lines and ALL PASS."""

import json
import sys

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
fails = 0


def check(name, ok):
    global fails
    print(("PASS " if ok else "FAIL ") + name)
    fails += 0 if ok else 1


def has_owner():
    reply = bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner",
                          GLib.Variant("(s)", ("org.karchy.FilePicker",)), GLib.VariantType("(b)"),
                          Gio.DBusCallFlags.NONE, -1, None)
    return reply.unpack()[0]


for _ in range(200):
    if has_owner():
        break
    GLib.usleep(50000)
check("the shell side holds org.karchy.FilePicker", has_owner())


def pick(request):
    reply = bus.call_sync("org.karchy.FilePicker", "/org/karchy/FilePicker", "org.karchy.FilePicker", "Pick",
                          GLib.Variant("(s)", (json.dumps(request),)), GLib.VariantType("(us)"),
                          Gio.DBusCallFlags.NONE, 10000, None)
    return reply.unpack()


response, text = pick({"id": "/r/1", "kind": "save", "title": "Save", "currentName": "a.txt", "currentFilter": 1})
result = json.loads(text) if text else {}
check("Pick answers when the picker finishes", response == 0)
check("with the files", result.get("uris") == ["file:///picked/save"])
check("the choices", result.get("choices") == [["seen", "a.txt"]])
check("and the type chosen", result.get("currentFilter") == 1)
check("a canceled pick is response 1, no result", pick({"id": "/r/2", "kind": "open", "title": "cancel"}) == (1, ""))
check("the same request twice is refused", pick({"id": "", "kind": "open", "title": "x"}) == (1, ""))

# Close: the request left waiting is answered 1 when the app gives up.
loop = GLib.MainLoop()
got = {}


def answered(source, res):
    got["reply"] = source.call_finish(res).unpack()
    loop.quit()


# The pick is taken at once (Accepted, to this caller), though nobody has
# chosen yet: the GTK 3 module waits only so long for that.
accepted = []
bus.signal_subscribe("org.karchy.FilePicker", "org.karchy.FilePicker", "Accepted", "/org/karchy/FilePicker", None,
                     Gio.DBusSignalFlags.NONE, lambda *a: accepted.append(a[5].unpack()[0]))
bus.call("org.karchy.FilePicker", "/org/karchy/FilePicker", "org.karchy.FilePicker", "Pick",
         GLib.Variant("(s)", (json.dumps({"id": "/r/3", "kind": "open", "title": "wait"}),)), GLib.VariantType("(us)"),
         Gio.DBusCallFlags.NONE, 10000, None, answered)
GLib.timeout_add(300, lambda: bus.call("org.karchy.FilePicker", "/org/karchy/FilePicker", "org.karchy.FilePicker",
                                       "Close", GLib.Variant("(s)", ("/r/3",)), None, Gio.DBusCallFlags.NONE, -1,
                                       None, None) and False)
GLib.timeout_add_seconds(8, loop.quit)
loop.run()
check("Close answers a waiting pick with 1", got.get("reply") == (1, ""))
check("a pick is Accepted before it is answered", accepted == ["/r/3"])

# A caller that leaves the bus during its pick (an app that quit, D-209)
# takes the pick with it: the same id is free again afterwards.
leaver = """
import json, gi
from gi.repository import Gio, GLib
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
bus.call("org.karchy.FilePicker", "/org/karchy/FilePicker", "org.karchy.FilePicker", "Pick",
         GLib.Variant("(s)", (json.dumps({"id": "/r/4", "kind": "open", "title": "wait"}),)), GLib.VariantType("(us)"),
         Gio.DBusCallFlags.NONE, 10000, None, None)
bus.flush_sync(None)
GLib.usleep(300000)
"""
import subprocess  # noqa: E402
subprocess.run([sys.executable, "-c", leaver], check=False)
GLib.usleep(300000)
check("a caller that leaves takes its pick with it", pick({"id": "/r/4", "kind": "open", "title": "x"})[0] == 0)

print("ALL PASS" if fails == 0 else f"{fails} FAILED")
sys.exit(1 if fails else 0)
