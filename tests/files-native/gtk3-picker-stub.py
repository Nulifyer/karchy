#!/usr/bin/env python3
"""A stand-in for the shell's org.karchy.FilePicker, for gtk3-dialogs.py:
each Pick is taken (the Accepted signal, to the caller alone) and answered
by the scenario its title names, after a moment (a person choosing), and
every request and Close is written to the log, one JSON line each. A
scenario's result may be text, sent as it is: answers the real shell never
gives.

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
    if title in ("never", "silent"):
        return None
    raw = {
        "truncated": '{"uris": ["file:///tmp/karchy-gtk3/a.txt"',
        "not-object": '["file:///tmp/karchy-gtk3/a.txt"]',
        "no-uris": "{}",
        "uri-number": '{"uris": [1]}',
        "not-uri": '{"uris": ["/tmp/karchy-gtk3/a.txt"]}',
        "junk-1mb": "x" * (1 << 20),
    }
    if title in raw:
        return 0, raw[title]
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
        "bytes": ["file:///tmp/karchy-gtk3/caf%E9.txt"],
    }.get(title, ["file:///tmp/karchy-gtk3/a.txt"])
    result = {"uris": files}
    if title == "choices":
        result["currentFilter"] = 1
        result["choices"] = [["encoding", "utf16"], ["bom", "true"]]
    if title == "grid":
        result["choices"] = [["karchy-extra-0", "1"]]
    if title == "extra":
        result["choices"] = [["karchy-extra-0", "true"], ["karchy-extra-1", "2"]]
    if title == "bad-types":
        result["choices"] = "utf16"
        result["currentFilter"] = "1"
    if title == "answer-1mb":
        result["padding"] = "x" * (1 << 20)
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
    title = request["title"]
    # "silent": a Files that holds the name but never takes the pick; its
    # answer comes long after. "slow": taken, then a person slower than
    # the module waits for Files to take a pick.
    if title != "silent":
        conn.emit_signal(sender, "/org/karchy/FilePicker", "org.karchy.FilePicker", "Accepted",
                         GLib.Variant("(s)", (request["id"],)))
    reply = answer(request)
    if title == "silent":
        reply = (0, {"uris": ["file:///tmp/karchy-gtk3/a.txt"]})
    elif reply is None:
        waiting[request["id"]] = invocation
        return

    def later():
        text = reply[1] if isinstance(reply[1], str) else json.dumps(reply[1])
        invocation.return_value(GLib.Variant("(us)", (reply[0], text)))
        return False

    GLib.timeout_add(7000 if title in ("silent", "slow") else 150, later)


bus = Gio.bus_get_sync(Gio.BusType.SESSION)
node = Gio.DBusNodeInfo.new_for_xml(XML)
bus.register_object("/org/karchy/FilePicker", node.interfaces[0], on_call)
loop = GLib.MainLoop()
Gio.bus_own_name_on_connection(bus, "org.karchy.FilePicker", Gio.BusNameOwnerFlags.NONE,
                               lambda *a: log({"ready": True}), lambda *a: loop.quit())
loop.run()
