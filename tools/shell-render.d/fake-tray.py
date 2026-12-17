#!/usr/bin/env python3
"""Stand-in tray icons for tools/shell-render, on the session bus of the
window's own at the address given, so the bar's tray can be drawn and clicked
without this desktop's apps or its tray.

    fake-tray.py <bus address> <log file> <id>[:menu]...

An item named with :menu publishes a D-Bus menu, as most apps do. One without
publishes none and draws its own, as a Windows app under Wine does. Each call
an item gets is written to the log file, a line: "<id> ContextMenu 12 34".
"""
import sys

from gi.repository import Gio, GLib

address, log = sys.argv[1], sys.argv[2]
specs = sys.argv[3:]

MENU = '<property name="Menu" type="o" access="read"/>'
XML = """
<node>
  <interface name="org.kde.StatusNotifierItem">
    <property name="Category" type="s" access="read"/>
    <property name="Id" type="s" access="read"/>
    <property name="Title" type="s" access="read"/>
    <property name="Status" type="s" access="read"/>
    <property name="WindowId" type="i" access="read"/>
    <property name="IconPixmap" type="a(iiay)" access="read"/>
    <property name="ItemIsMenu" type="b" access="read"/>
    %s
    <method name="ContextMenu"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
    <method name="Activate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
    <method name="SecondaryActivate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
    <method name="Scroll"><arg type="i" direction="in"/><arg type="s" direction="in"/></method>
  </interface>
</node>
"""

# The icon: a light disc, as ARGB32 in network byte order.
SIZE = 32
DISC = b"".join(
    b"\xff\xc0\xca\xf5" if (x - 15.5) ** 2 + (y - 15.5) ** 2 <= 12 ** 2 else b"\x00\x00\x00\x00"
    for y in range(SIZE) for x in range(SIZE))

connections = []


def item(spec):
    name, _, kind = spec.partition(":")
    has_menu = kind == "menu"
    values = {
        "Category": GLib.Variant("s", "ApplicationStatus"),
        "Id": GLib.Variant("s", name),
        "Title": GLib.Variant("s", name),
        "Status": GLib.Variant("s", "Active"),
        "WindowId": GLib.Variant("i", 0),
        "IconPixmap": GLib.Variant("a(iiay)", [(SIZE, SIZE, DISC)]),
        "ItemIsMenu": GLib.Variant("b", False),
        "Menu": GLib.Variant("o", "/MenuBar"),
    }

    def call(_conn, _sender, _path, _iface, method, params, invocation):
        with open(log, "a", encoding="utf-8") as handle:
            handle.write(" ".join([name, method] + [str(value) for value in params.unpack()]) + "\n")
        invocation.return_value(None)

    def get(_conn, _sender, _path, _iface, prop):
        return values.get(prop)

    connection = Gio.DBusConnection.new_for_address_sync(
        address,
        Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION,
        None, None)
    info = Gio.DBusNodeInfo.new_for_xml(XML % (MENU if has_menu else ""))
    connection.register_object("/StatusNotifierItem", info.interfaces[0], call, get, None)

    # The shell is the watcher; an item tells it once it is there.
    def appeared(conn, _name, _owner):
        conn.call("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher",
                  "org.kde.StatusNotifierWatcher", "RegisterStatusNotifierItem",
                  GLib.Variant("(s)", (conn.get_unique_name(),)), None,
                  Gio.DBusCallFlags.NONE, -1, None, None)

    Gio.bus_watch_name_on_connection(connection, "org.kde.StatusNotifierWatcher",
                                     Gio.BusNameWatcherFlags.NONE, appeared, None)
    connections.append(connection)


for spec in specs:
    item(spec)
GLib.MainLoop().run()
