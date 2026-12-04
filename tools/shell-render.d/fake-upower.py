#!/usr/bin/env python3
"""A stand-in UPower for tools/shell-render: one laptop battery, on the bus at
the address given, so a page that reads the battery (Settings › Power's
charge at the top) can be drawn on a computer without one.

    fake-upower.py <bus address> <state>:<percent>[:<minutes>]

state is charging, discharging, full or holding (plugged in, held at a charge
limit); minutes is the time to full or to empty UPower reports.
"""
import sys

from gi.repository import Gio, GLib

STATES = {"charging": 1, "discharging": 2, "full": 4, "holding": 5}

address, spec = sys.argv[1], sys.argv[2]
parts = spec.split(":")
state = parts[0]
percent = float(parts[1]) if len(parts) > 1 else 62.0
minutes = int(parts[2]) if len(parts) > 2 else 135
if state not in STATES:
    sys.exit(f"fake-upower: state is one of {', '.join(STATES)}, not {state}")

XML = """
<node>
  <interface name="org.freedesktop.UPower">
    <method name="EnumerateDevices"><arg type="ao" direction="out"/></method>
    <method name="GetDisplayDevice"><arg type="o" direction="out"/></method>
    <method name="GetCriticalAction"><arg type="s" direction="out"/></method>
    <signal name="DeviceAdded"><arg type="o"/></signal>
    <signal name="DeviceRemoved"><arg type="o"/></signal>
    <property name="DaemonVersion" type="s" access="read"/>
    <property name="OnBattery" type="b" access="read"/>
    <property name="LidIsClosed" type="b" access="read"/>
    <property name="LidIsPresent" type="b" access="read"/>
  </interface>
  <interface name="org.freedesktop.UPower.Device">
    <method name="Refresh"/>
    <property name="NativePath" type="s" access="read"/>
    <property name="Vendor" type="s" access="read"/>
    <property name="Model" type="s" access="read"/>
    <property name="Serial" type="s" access="read"/>
    <property name="UpdateTime" type="t" access="read"/>
    <property name="Type" type="u" access="read"/>
    <property name="PowerSupply" type="b" access="read"/>
    <property name="HasHistory" type="b" access="read"/>
    <property name="HasStatistics" type="b" access="read"/>
    <property name="Online" type="b" access="read"/>
    <property name="Energy" type="d" access="read"/>
    <property name="EnergyEmpty" type="d" access="read"/>
    <property name="EnergyFull" type="d" access="read"/>
    <property name="EnergyFullDesign" type="d" access="read"/>
    <property name="EnergyRate" type="d" access="read"/>
    <property name="Voltage" type="d" access="read"/>
    <property name="ChargeCycles" type="i" access="read"/>
    <property name="Luminosity" type="d" access="read"/>
    <property name="TimeToEmpty" type="x" access="read"/>
    <property name="TimeToFull" type="x" access="read"/>
    <property name="Percentage" type="d" access="read"/>
    <property name="Temperature" type="d" access="read"/>
    <property name="IsPresent" type="b" access="read"/>
    <property name="State" type="u" access="read"/>
    <property name="IsRechargeable" type="b" access="read"/>
    <property name="Capacity" type="d" access="read"/>
    <property name="Technology" type="u" access="read"/>
    <property name="WarningLevel" type="u" access="read"/>
    <property name="BatteryLevel" type="u" access="read"/>
    <property name="IconName" type="s" access="read"/>
  </interface>
</node>
"""

info = Gio.DBusNodeInfo.new_for_xml(XML)
on_battery = state == "discharging"
rate = 0.0 if state in ("full", "holding") else 9.6
DEVICE = {
    "NativePath": GLib.Variant("s", "BAT1"),
    "Vendor": GLib.Variant("s", "Example"),
    "Model": GLib.Variant("s", "Battery"),
    "Serial": GLib.Variant("s", ""),
    "UpdateTime": GLib.Variant("t", 0),
    "Type": GLib.Variant("u", 2),
    "PowerSupply": GLib.Variant("b", True),
    "HasHistory": GLib.Variant("b", False),
    "HasStatistics": GLib.Variant("b", False),
    "Online": GLib.Variant("b", False),
    "Energy": GLib.Variant("d", 55.0 * percent / 100),
    "EnergyEmpty": GLib.Variant("d", 0.0),
    "EnergyFull": GLib.Variant("d", 55.0),
    "EnergyFullDesign": GLib.Variant("d", 61.0),
    "EnergyRate": GLib.Variant("d", rate),
    "Voltage": GLib.Variant("d", 15.6),
    "ChargeCycles": GLib.Variant("i", 214),
    "Luminosity": GLib.Variant("d", 0.0),
    "TimeToEmpty": GLib.Variant("x", minutes * 60 if state == "discharging" else 0),
    "TimeToFull": GLib.Variant("x", minutes * 60 if state == "charging" else 0),
    "Percentage": GLib.Variant("d", percent),
    "Temperature": GLib.Variant("d", 0.0),
    "IsPresent": GLib.Variant("b", True),
    "State": GLib.Variant("u", STATES[state]),
    "IsRechargeable": GLib.Variant("b", True),
    "Capacity": GLib.Variant("d", 90.0),
    "Technology": GLib.Variant("u", 1),
    "WarningLevel": GLib.Variant("u", 1),
    "BatteryLevel": GLib.Variant("u", 1),
    "IconName": GLib.Variant("s", "battery-good-symbolic"),
}
MANAGER = {
    "DaemonVersion": GLib.Variant("s", "1.91.5"),
    "OnBattery": GLib.Variant("b", on_battery),
    "LidIsClosed": GLib.Variant("b", False),
    "LidIsPresent": GLib.Variant("b", True),
}
BATTERY = "/org/freedesktop/UPower/devices/battery_BAT1"
DISPLAY = "/org/freedesktop/UPower/devices/DisplayDevice"


def manager_call(conn, sender, path, iface, method, params, invocation):
    if method == "EnumerateDevices":
        invocation.return_value(GLib.Variant("(ao)", ([BATTERY],)))
    elif method == "GetDisplayDevice":
        invocation.return_value(GLib.Variant("(o)", (DISPLAY,)))
    elif method == "GetCriticalAction":
        invocation.return_value(GLib.Variant("(s)", ("Hibernate",)))
    else:
        invocation.return_dbus_error("org.freedesktop.DBus.Error.UnknownMethod", method)


def device_call(conn, sender, path, iface, method, params, invocation):
    invocation.return_value(None)


def getter(table):
    return lambda conn, sender, path, iface, name: table.get(name)


conn = Gio.DBusConnection.new_for_address_sync(
    address,
    Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION,
    None,
    None,
)
conn.register_object("/org/freedesktop/UPower", info.interfaces[0], manager_call, getter(MANAGER), None)
for path in (BATTERY, DISPLAY):
    conn.register_object(path, info.interfaces[1], device_call, getter(DEVICE), None)
Gio.bus_own_name_on_connection(conn, "org.freedesktop.UPower", Gio.BusNameOwnerFlags.NONE, None, None)
GLib.MainLoop().run()
