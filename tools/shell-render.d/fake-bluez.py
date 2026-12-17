#!/usr/bin/env python3
"""A stand-in BlueZ for tools/shell-render: one adapter that is on and
searching, and made-up devices, on the bus at the address given, so the
Bluetooth panel and Settings › Bluetooth can be drawn without a radio and
without this computer's own devices.

    fake-bluez.py <bus address>

The devices: headphones that are connected (battery 80%), a paired keyboard,
and nearby a speaker, a watch and three lights that all give the same name.
Connecting, pairing and searching are answered and change nothing.
"""
import sys

from gi.repository import Gio, GLib

address = sys.argv[1]
ADAPTER = "/org/bluez/hci0"

XML = """
<node>
  <interface name="org.freedesktop.DBus.ObjectManager">
    <method name="GetManagedObjects"><arg type="a{oa{sa{sv}}}" direction="out"/></method>
    <signal name="InterfacesAdded"><arg type="o"/><arg type="a{sa{sv}}"/></signal>
    <signal name="InterfacesRemoved"><arg type="o"/><arg type="as"/></signal>
  </interface>
  <interface name="org.bluez.Adapter1">
    <method name="StartDiscovery"/>
    <method name="StopDiscovery"/>
    <method name="SetDiscoveryFilter"><arg type="a{sv}" direction="in"/></method>
    <method name="RemoveDevice"><arg type="o" direction="in"/></method>
    <property name="Address" type="s" access="read"/>
    <property name="AddressType" type="s" access="read"/>
    <property name="Name" type="s" access="read"/>
    <property name="Alias" type="s" access="readwrite"/>
    <property name="Class" type="u" access="read"/>
    <property name="Powered" type="b" access="readwrite"/>
    <property name="PowerState" type="s" access="read"/>
    <property name="Discoverable" type="b" access="readwrite"/>
    <property name="DiscoverableTimeout" type="u" access="readwrite"/>
    <property name="Pairable" type="b" access="readwrite"/>
    <property name="PairableTimeout" type="u" access="readwrite"/>
    <property name="Discovering" type="b" access="read"/>
    <property name="UUIDs" type="as" access="read"/>
  </interface>
  <interface name="org.bluez.Device1">
    <method name="Connect"/>
    <method name="Disconnect"/>
    <method name="Pair"/>
    <method name="CancelPairing"/>
    <property name="Address" type="s" access="read"/>
    <property name="AddressType" type="s" access="read"/>
    <property name="Name" type="s" access="read"/>
    <property name="Alias" type="s" access="readwrite"/>
    <property name="Icon" type="s" access="read"/>
    <property name="Class" type="u" access="read"/>
    <property name="Paired" type="b" access="read"/>
    <property name="Bonded" type="b" access="read"/>
    <property name="Trusted" type="b" access="readwrite"/>
    <property name="Blocked" type="b" access="readwrite"/>
    <property name="WakeAllowed" type="b" access="readwrite"/>
    <property name="LegacyPairing" type="b" access="read"/>
    <property name="Connected" type="b" access="read"/>
    <property name="ServicesResolved" type="b" access="read"/>
    <property name="Adapter" type="o" access="read"/>
    <property name="UUIDs" type="as" access="read"/>
  </interface>
  <interface name="org.bluez.Battery1">
    <property name="Percentage" type="y" access="read"/>
  </interface>
</node>
"""

info = Gio.DBusNodeInfo.new_for_xml(XML)
MANAGER, ADAPTER1, DEVICE1, BATTERY1 = info.interfaces

adapter = {
    "Address": GLib.Variant("s", "00:1A:7D:DA:71:13"),
    "AddressType": GLib.Variant("s", "public"),
    "Name": GLib.Variant("s", "framework"),
    "Alias": GLib.Variant("s", "framework"),
    "Class": GLib.Variant("u", 0x6c010c),
    "Powered": GLib.Variant("b", True),
    "PowerState": GLib.Variant("s", "on"),
    "Discoverable": GLib.Variant("b", False),
    "DiscoverableTimeout": GLib.Variant("u", 180),
    "Pairable": GLib.Variant("b", True),
    "PairableTimeout": GLib.Variant("u", 0),
    "Discovering": GLib.Variant("b", True),
    "UUIDs": GLib.Variant("as", []),
}


def device(mac, name, icon, paired=False, connected=False):
    return {
        "Address": GLib.Variant("s", mac),
        "AddressType": GLib.Variant("s", "public"),
        "Name": GLib.Variant("s", name),
        "Alias": GLib.Variant("s", name),
        "Icon": GLib.Variant("s", icon),
        "Class": GLib.Variant("u", 0),
        "Paired": GLib.Variant("b", paired),
        "Bonded": GLib.Variant("b", paired),
        "Trusted": GLib.Variant("b", paired),
        "Blocked": GLib.Variant("b", False),
        "WakeAllowed": GLib.Variant("b", False),
        "LegacyPairing": GLib.Variant("b", False),
        "Connected": GLib.Variant("b", connected),
        "ServicesResolved": GLib.Variant("b", connected),
        "Adapter": GLib.Variant("o", ADAPTER),
        "UUIDs": GLib.Variant("as", []),
    }


DEVICES = [
    device("AC:80:0A:3F:21:07", "WH-1000XM5", "audio-headset", paired=True, connected=True),
    device("D4:57:63:9B:10:E2", "MX Keys", "input-keyboard", paired=True),
    device("F0:13:C3:44:8A:5D", "Kitchen speaker", "audio-card"),
    device("C8:2B:96:0E:71:3A", "Govee H6159", "unknown"),
    device("C8:2B:96:0E:74:B1", "Govee H6159", "unknown"),
    device("C8:2B:96:0E:7F:0C", "Govee H6159", "unknown"),
    device("E1:9A:40:2C:55:D8", "Mira's watch", "unknown"),
]
BATTERY = {"Percentage": GLib.Variant("y", 80)}


def path_of(dev):
    return ADAPTER + "/dev_" + dev["Address"].get_string().replace(":", "_")


def managed():
    objects = {ADAPTER: {"org.bluez.Adapter1": adapter}}
    for dev in DEVICES:
        objects[path_of(dev)] = {"org.bluez.Device1": dev}
        if dev["Connected"].get_boolean():
            objects[path_of(dev)]["org.bluez.Battery1"] = BATTERY
    return objects


def call(conn, sender, path, iface, method, params, invocation):
    if method == "GetManagedObjects":
        invocation.return_value(GLib.Variant("(a{oa{sa{sv}}})", (managed(),)))
    else:
        invocation.return_value(None)


def getter(table):
    return lambda conn, sender, path, iface, name: table.get(name)


def setter(conn, sender, path, iface, name, value):
    return True


conn = Gio.DBusConnection.new_for_address_sync(
    address,
    Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION,
    None,
    None,
)
conn.register_object("/", MANAGER, call, None, None)
conn.register_object(ADAPTER, ADAPTER1, call, getter(adapter), setter)
for dev in DEVICES:
    conn.register_object(path_of(dev), DEVICE1, call, getter(dev), setter)
    if dev["Connected"].get_boolean():
        conn.register_object(path_of(dev), BATTERY1, call, getter(BATTERY), None)
Gio.bus_own_name_on_connection(conn, "org.bluez", Gio.BusNameOwnerFlags.NONE, None, None)
GLib.MainLoop().run()
