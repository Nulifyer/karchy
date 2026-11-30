#!/usr/bin/env python3
"""karchy-files-portal (bin/), Files' backend for the file chooser portal
(D-207), between stand-ins on a private session bus: the shell's
org.karchy.FilePicker and GTK's backend.

    dbus-run-session -- python3 tests/files-portal.py [repo]

- With the shell: a request reaches it as JSON (filters, a current filter
  that isn't among them added, a folder as text, choices), and its answer
  reaches the app as the portal's types (uris, choices, current_filter).
- The shell cancels: the app gets response 1.
- The app gives up (Request.Close): the shell is told, the app gets 1.
- Without the shell: the request goes to GTK's backend unchanged and its
  answer comes back unchanged.
"""

import json
import os
import subprocess
import sys

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

REPO = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".")
NAME = "org.freedesktop.impl.portal.desktop.karchy"
PATH = "/org/freedesktop/portal/desktop"
IFACE = "org.freedesktop.impl.portal.FileChooser"
SHELL = "org.karchy.FilePicker"
GTK = "org.freedesktop.impl.portal.desktop.gtk"

checks = 0
failures = 0


def eq(got, want, what):
    global checks, failures
    checks += 1
    if got != want:
        failures += 1
        print(f"FAIL: {what}: got {got!r}, want {want!r}")


bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
loop = GLib.MainLoop()


def run(seconds=10):
    timer = GLib.timeout_add_seconds(seconds, lambda: (print("FAIL: timed out"), loop.quit()))
    loop.run()
    GLib.source_remove(timer)


# ---------------------------------------------------------------- stand-ins

SHELL_XML = Gio.DBusNodeInfo.new_for_xml(
    f"""<node><interface name="{SHELL}">
  <method name="Pick"><arg type="s" direction="in"/><arg type="u" direction="out"/><arg type="s" direction="out"/></method>
  <method name="Close"><arg type="s" direction="in"/></method>
</interface></node>""")
ARGS = """<arg type="o" direction="in"/><arg type="s" direction="in"/><arg type="s" direction="in"/>
  <arg type="s" direction="in"/><arg type="a{sv}" direction="in"/><arg type="u" direction="out"/><arg type="a{sv}" direction="out"/>"""
GTK_XML = Gio.DBusNodeInfo.new_for_xml(
    f'<node><interface name="{IFACE}"><method name="OpenFile">{ARGS}</method><method name="SaveFile">{ARGS}</method></interface></node>')

shell = {"requests": [], "closed": [], "answer": None, "held": None}
gtk = {"params": None}


def shell_call(_bus, _sender, _path, _iface, method, params, invocation):
    if method == "Pick":
        request = json.loads(params.unpack()[0])
        shell["requests"].append(request)
        if shell["answer"] is None:
            shell["held"] = invocation  # answered when closed
        else:
            response, result = shell["answer"]
            invocation.return_value(GLib.Variant("(us)", (response, json.dumps(result))))
    else:
        shell["closed"].append(params.unpack()[0])
        invocation.return_value(None)
        if shell["held"]:
            shell["held"].return_value(GLib.Variant("(us)", (1, "")))
            shell["held"] = None


def gtk_call(_bus, _sender, _path, _iface, _method, params, invocation):
    gtk["params"] = params
    invocation.return_value(GLib.Variant("(ua{sv})", (0, {"uris": GLib.Variant("as", ["file:///from/gtk"])})))


def own(name, node, handler):
    registration = bus.register_object(SHELL_PATH if name == SHELL else PATH, node.interfaces[0], handler, None, None)
    reply = bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                          GLib.Variant("(su)", (name, 4)), GLib.VariantType("(u)"), Gio.DBusCallFlags.NONE, -1, None)
    assert reply.unpack()[0] == 1, name
    return registration


def disown(name, registration):
    bus.unregister_object(registration)
    bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ReleaseName",
                  GLib.Variant("(s)", (name,)), None, Gio.DBusCallFlags.NONE, -1, None)


SHELL_PATH = "/org/karchy/FilePicker"

# ---------------------------------------------------------------- the backend

backend = subprocess.Popen([sys.executable, os.path.join(REPO, "bin/karchy-files-portal")])


def wait_for_backend():
    for _ in range(100):
        has = bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner",
                            GLib.Variant("(s)", (NAME,)), GLib.VariantType("(b)"), Gio.DBusCallFlags.NONE, -1, None)
        if has.unpack()[0]:
            return
        GLib.usleep(50000)
    raise SystemExit("the backend never took its name")


wait_for_backend()

FILTERS = [("Images", [(0, "*.png"), (1, "image/jpeg")]), ("All files", [(0, "*")])]


def ask(method, handle, options, then):
    params = GLib.Variant("(osssa{sv})", (handle, "org.example.App", "wayland:abc", "Pick one", options))

    def done(source, res):
        then(source.call_finish(res).unpack())
        loop.quit()

    bus.call(NAME, PATH, IFACE, method, params, GLib.VariantType("(ua{sv})"), Gio.DBusCallFlags.NONE, 20000, None, done)


# 1. Through the shell.
registration = own(SHELL, SHELL_XML, shell_call)
shell["answer"] = (0, {"uris": ["file:///home/ann/a.png", "file:///home/ann/b.png"], "choices": [["encoding", "utf8"]],
                       "currentFilter": 1})
options = {
    "filters": GLib.Variant("a(sa(us))", FILTERS),
    "current_filter": GLib.Variant("(sa(us))", ("Text", [(0, "*.txt")])),
    "current_folder": GLib.Variant("ay", b"/home/ann/My Pictures\0"),
    "multiple": GLib.Variant("b", True),
    "choices": GLib.Variant("a(ssa(ss)s)", [("encoding", "Encoding", [("utf8", "UTF-8"), ("latin1", "Latin-1")], "utf8"),
                                            ("ro", "Open read-only", [], "false")]),
    "accept_label": GLib.Variant("s", "_Import"),
}
result = {}
ask("OpenFile", "/org/freedesktop/portal/desktop/request/1_1/t1", options, lambda r: result.update(reply=r))
run()
request = shell["requests"][-1]
eq(request["kind"], "open", "an OpenFile is an open")
eq(request["id"], "/org/freedesktop/portal/desktop/request/1_1/t1", "the request is known by its handle")
eq(request["title"], "Pick one", "with the app's title")
eq(request["app"], "org.example.App", "and the app")
eq(request["multiple"], True, "several files")
eq(request["acceptLabel"], "_Import", "the app's label as it gave it")
eq(request["currentFolder"], "/home/ann/My Pictures", "the folder as text, without its NUL")
eq([f["name"] for f in request["filters"]], ["Images", "All files", "Text"], "a current filter not among the filters is added")
eq(request["filters"][0]["rules"], [{"type": 0, "pattern": "*.png"}, {"type": 1, "pattern": "image/jpeg"}], "a filter's rules")
eq(request["currentFilter"], 2, "and chosen")
eq(request["choices"][0]["options"][1], {"id": "latin1", "label": "Latin-1"}, "a choice's options")
eq(request["choices"][1]["value"], "false", "a checkbox choice")
response, results = result["reply"]
eq(response, 0, "chosen")
eq(results.get("uris"), ["file:///home/ann/a.png", "file:///home/ann/b.png"], "the files as the shell gave them")
eq(results.get("choices"), [("encoding", "utf8")], "the choices as the portal's pairs")
eq(results.get("current_filter"), ("All files", [(0, "*")]), "the type chosen, as the portal's filter")

# 2. The shell cancels.
shell["answer"] = (1, {})
ask("SaveFile", "/org/freedesktop/portal/desktop/request/1_1/t2", {"current_name": GLib.Variant("s", "report.odt")},
    lambda r: result.update(reply=r))
run()
eq(shell["requests"][-1]["kind"], "save", "a SaveFile is a save")
eq(shell["requests"][-1]["currentName"], "report.odt", "with its name")
eq(result["reply"], (1, {}), "a canceled dialog is response 1, nothing else")

# 3. The app gives up while the dialog is open.
shell["answer"] = None
handle = "/org/freedesktop/portal/desktop/request/1_1/t3"
ask("OpenFile", handle, {}, lambda r: result.update(reply=r))


def close_it():
    bus.call(NAME, handle, "org.freedesktop.impl.portal.Request", "Close", None, None, Gio.DBusCallFlags.NONE, -1,
             None, None)
    return False


GLib.timeout_add(300, close_it)
run()
eq(shell["closed"], [handle], "the shell is told the app gave up")
eq(result["reply"][0], 1, "and the app gets response 1")
disown(SHELL, registration)

# 4. No shell: GTK's dialog, the request as it came.
registration = own(GTK, GTK_XML, gtk_call)
options = {"filters": GLib.Variant("a(sa(us))", FILTERS), "current_folder": GLib.Variant("ay", b"/tmp\0")}
ask("OpenFile", "/org/freedesktop/portal/desktop/request/1_1/t4", options, lambda r: result.update(reply=r))
run()
eq(result["reply"], (0, {"uris": ["file:///from/gtk"]}), "GTK's answer comes back as it is")
sent = GLib.Variant("(osssa{sv})", ("/org/freedesktop/portal/desktop/request/1_1/t4", "org.example.App", "wayland:abc",
                                     "Pick one", options))
eq(gtk["params"].print_(True) if gtk["params"] else None, sent.print_(True), "GTK gets the request unchanged")
disown(GTK, registration)

backend.terminate()
backend.wait(5)
print(f"files-portal: {checks - failures} of {checks} checks passed")
sys.exit(1 if failures else 0)
