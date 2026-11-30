#!/usr/bin/env python3
"""A stand-in for the shell's org.karchy.FilePicker, for gtk3-dialogs.py:
each Pick is answered by the scenario its title names, after a moment (a
person choosing), and every request and Close is written to the log, one
JSON line each.

    gtk3-picker-stub.py <log>
"""
import json
import os
import sys

from gi.repository import Gio, GLib

LOG = sys.argv[1]
XML = """
<node>
  <interface name="org.karchy.FilePicker">
    <method name="Pick">
      <arg type="s" name="request" direction="in"/>
      <arg type="u" name="response" direction="out"/>
      <arg type="s" name="result" direction="out"/>
    </method>
    <method name="Close">
      <arg type="s" name="id" direction="in"/>
    </method>
  </interface>
</node>
"""
waiting = {}


def log(entry):
    with open(LOG, "a") as f:
        f.write(json.dumps(entry) + "\n")


def answer(request):
    title = request["title"]
    if title == "cancel":
        return 1, {}
    if title == "leave":
        # Files goes away during the pick.
        os._exit(0)
    if title == "never":
        return None
    files = {
        "open": ["file:///tmp/karchy-gtk3/a.txt"],
        "async": ["file:///tmp/karchy-gtk3/a.txt"],
        "save": ["file:///tmp/karchy-gtk3/new.txt"],
        "save-own-question": ["file:///tmp/karchy-gtk3/new.txt"],
        "folder": ["file:///tmp/karchy-gtk3/sub"],
        "multiple": ["file:///tmp/karchy-gtk3/a.txt", "file:///tmp/karchy-gtk3/b.txt"],
        "own-button": ["file:///tmp/karchy-gtk3/a.txt"],
        "choices": ["file:///tmp/karchy-gtk3/a.txt"],
        "extra": ["file:///tmp/karchy-gtk3/a.txt"],
        "again": ["file:///tmp/karchy-gtk3/b.txt"],
        "button": ["file:///tmp/karchy-gtk3/sub"],
    }.get(title, ["file:///tmp/karchy-gtk3/a.txt"])
    result = {"uris": files}
    if title == "choices":
        result["currentFilter"] = 1
        result["choices"] = [["encoding", "utf16"], ["bom", "true"]]
    if title == "grid":
        result["choices"] = [["karchy-extra-0", "1"]]
    if title == "extra":
        result["choices"] = [["karchy-extra-0", "true"], ["karchy-extra-1", "2"]]
    return 0, result


def on_call(conn, sender, path, iface, method, params, invocation):
    if method == "Close":
        (request_id,) = params.unpack()
        log({"close": request_id})
        pending = waiting.pop(request_id, None)
        if pending:
            pending.return_value(GLib.Variant("(us)", (1, "{}")))
        invocation.return_value(None)
        return
    (text,) = params.unpack()
    request = json.loads(text)
    log({"request": request})
    reply = answer(request)
    if reply is None:
        waiting[request["id"]] = invocation
        return

    def later():
        invocation.return_value(GLib.Variant("(us)", (reply[0], json.dumps(reply[1]))))
        return False

    GLib.timeout_add(150, later)


bus = Gio.bus_get_sync(Gio.BusType.SESSION)
node = Gio.DBusNodeInfo.new_for_xml(XML)
bus.register_object("/org/karchy/FilePicker", node.interfaces[0], on_call)
loop = GLib.MainLoop()
Gio.bus_own_name_on_connection(bus, "org.karchy.FilePicker", Gio.BusNameOwnerFlags.NONE,
                               lambda *a: log({"ready": True}), lambda *a: loop.quit())
loop.run()
