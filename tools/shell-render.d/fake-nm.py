#!/usr/bin/env python3
"""A stand-in NetworkManager for tools/shell-render: one Wi-Fi adapter that
is on and not connected, and made-up networks around it, on the bus at the
address given, so the network panel can be drawn without a radio and without
the networks around this computer.

    fake-nm.py <bus address>

The networks: one with a password (WPA2), one of a company (WPA2 Enterprise),
one newer (WPA3) and an open one. Searching, connecting and every setting are
answered and change nothing.
"""
import sys

from gi.repository import Gio, GLib

address = sys.argv[1]
NM = "/org/freedesktop/NetworkManager"
DEVICE = NM + "/Devices/1"
NONE = "/"


def v(kind, value):
    return GLib.Variant(kind, value)


def access_point(ssid, strength, frequency, flags, wpa, rsn, mac):
    return {
        "Flags": v("u", flags),
        "WpaFlags": v("u", wpa),
        "RsnFlags": v("u", rsn),
        "Ssid": v("ay", list(ssid.encode())),
        "Frequency": v("u", frequency),
        "HwAddress": v("s", mac),
        "Mode": v("u", 2),
        "MaxBitrate": v("u", 540000),
        "Bandwidth": v("u", 80),
        "Strength": v("y", strength),
        "LastSeen": v("i", 100),
    }


# Privacy, and the key management of each kind: PSK 0x100, 802.1X 0x200,
# SAE 0x400, with CCMP as pair and group cipher (0x8 | 0x80).
POINTS = [
    access_point("Harbour Café", 82, 5180, 1, 0, 0x188, "3C:84:6A:10:22:01"),
    access_point("Northwind Staff", 71, 5240, 1, 0, 0x288, "3C:84:6A:10:22:02"),
    access_point("Mira's flat", 58, 2437, 1, 0, 0x488, "3C:84:6A:10:22:03"),
    access_point("Station free Wi-Fi", 40, 2412, 0, 0, 0, "3C:84:6A:10:22:04"),
]
PATHS = ["%s/AccessPoint/%d" % (NM, i + 1) for i in range(len(POINTS))]

OBJECTS = {
    NM: {
        "org.freedesktop.NetworkManager": {
            "Devices": v("ao", [DEVICE]),
            "AllDevices": v("ao", [DEVICE]),
            "Checkpoints": v("ao", []),
            "NetworkingEnabled": v("b", True),
            "WirelessEnabled": v("b", True),
            "WirelessHardwareEnabled": v("b", True),
            "WwanEnabled": v("b", False),
            "WwanHardwareEnabled": v("b", True),
            "RadioFlags": v("u", 1),
            "ActiveConnections": v("ao", []),
            "PrimaryConnection": v("o", NONE),
            "PrimaryConnectionType": v("s", ""),
            "Metered": v("u", 0),
            "ActivatingConnection": v("o", NONE),
            "Startup": v("b", False),
            "Version": v("s", "1.56.0"),
            "VersionInfo": v("au", [0x013800]),
            "Capabilities": v("au", []),
            "State": v("u", 20),
            "Connectivity": v("u", 1),
            "ConnectivityCheckAvailable": v("b", False),
            "ConnectivityCheckEnabled": v("b", False),
            "ConnectivityCheckUri": v("s", ""),
            "GlobalDnsConfiguration": v("a{sv}", {}),
        },
    },
    NM + "/Settings": {
        "org.freedesktop.NetworkManager.Settings": {
            "Connections": v("ao", []),
            "Hostname": v("s", "render"),
            "CanModify": v("b", True),
            "VersionId": v("t", 1),
        },
    },
    DEVICE: {
        "org.freedesktop.NetworkManager.Device": {
            "Udi": v("s", "/sys/devices/virtual/net/wlan0"),
            "Path": v("s", ""),
            "Interface": v("s", "wlan0"),
            "IpInterface": v("s", ""),
            "Driver": v("s", "iwlwifi"),
            "DriverVersion": v("s", ""),
            "FirmwareVersion": v("s", ""),
            "Capabilities": v("u", 1),
            "State": v("u", 30),
            "StateReason": v("(uu)", (30, 0)),
            "ActiveConnection": v("o", NONE),
            "Ip4Config": v("o", NONE),
            "Dhcp4Config": v("o", NONE),
            "Ip6Config": v("o", NONE),
            "Dhcp6Config": v("o", NONE),
            "Managed": v("b", True),
            "Autoconnect": v("b", True),
            "FirmwareMissing": v("b", False),
            "NmPluginMissing": v("b", False),
            "DeviceType": v("u", 2),
            "AvailableConnections": v("ao", []),
            "PhysicalPortId": v("s", ""),
            "Mtu": v("u", 1500),
            "Metered": v("u", 0),
            "LldpNeighbors": v("aa{sv}", []),
            "Real": v("b", True),
            "Ip4Connectivity": v("u", 1),
            "Ip6Connectivity": v("u", 1),
            "InterfaceFlags": v("u", 1),
            "HwAddress": v("s", "A4:C3:F0:5D:19:7E"),
            "Ports": v("ao", []),
        },
        "org.freedesktop.NetworkManager.Device.Wireless": {
            "HwAddress": v("s", "A4:C3:F0:5D:19:7E"),
            "PermHwAddress": v("s", "A4:C3:F0:5D:19:7E"),
            "Mode": v("u", 2),
            "Bitrate": v("u", 0),
            "AccessPoints": v("ao", PATHS),
            "ActiveAccessPoint": v("o", NONE),
            "WirelessCapabilities": v("u", 0x7FF),
            "LastScan": v("x", 1000),
        },
    },
}
for path, point in zip(PATHS, POINTS):
    OBJECTS[path] = {"org.freedesktop.NetworkManager.AccessPoint": point}

# What each method answers; anything else answers nothing.
ANSWERS = {
    "GetDevices": v("(ao)", ([DEVICE],)),
    "GetAllDevices": v("(ao)", ([DEVICE],)),
    "GetAccessPoints": v("(ao)", (PATHS,)),
    "GetAllAccessPoints": v("(ao)", (PATHS,)),
    "ListConnections": v("(ao)", ([],)),
    "CheckConnectivity": v("(u)", (1,)),
    "GetPermissions": v("(a{ss})", ({},)),
    "state": v("(u)", (20,)),
}
METHODS = {
    "org.freedesktop.NetworkManager": """
      <method name="GetDevices"><arg type="ao" direction="out"/></method>
      <method name="GetAllDevices"><arg type="ao" direction="out"/></method>
      <method name="CheckConnectivity"><arg type="u" direction="out"/></method>
      <method name="GetPermissions"><arg type="a{ss}" direction="out"/></method>
      <method name="state"><arg type="u" direction="out"/></method>
      <method name="Enable"><arg type="b" direction="in"/></method>
      <method name="DeactivateConnection"><arg type="o" direction="in"/></method>
      <signal name="DeviceAdded"><arg type="o"/></signal>
      <signal name="DeviceRemoved"><arg type="o"/></signal>
      <signal name="StateChanged"><arg type="u"/></signal>""",
    "org.freedesktop.NetworkManager.Settings": """
      <method name="ListConnections"><arg type="ao" direction="out"/></method>
      <signal name="NewConnection"><arg type="o"/></signal>
      <signal name="ConnectionRemoved"><arg type="o"/></signal>""",
    "org.freedesktop.NetworkManager.Device": """
      <method name="Disconnect"/>
      <signal name="StateChanged"><arg type="u"/><arg type="u"/><arg type="u"/></signal>""",
    "org.freedesktop.NetworkManager.Device.Wireless": """
      <method name="GetAccessPoints"><arg type="ao" direction="out"/></method>
      <method name="GetAllAccessPoints"><arg type="ao" direction="out"/></method>
      <method name="RequestScan"><arg type="a{sv}" direction="in"/></method>
      <signal name="AccessPointAdded"><arg type="o"/></signal>
      <signal name="AccessPointRemoved"><arg type="o"/></signal>""",
}


def xml(interfaces):
    out = ["<node>"]
    for name, properties in interfaces.items():
        out.append('<interface name="%s">' % name)
        out.append(METHODS.get(name, ""))
        for key, value in properties.items():
            out.append(
                '<property name="%s" type="%s" access="readwrite"/>' % (key, value.get_type_string())
            )
        out.append("</interface>")
    out.append("</node>")
    return "".join(out)


def call(conn, sender, path, iface, method, params, invocation):
    invocation.return_value(ANSWERS.get(method))


def getter(interfaces):
    def get(conn, sender, path, iface, name):
        return interfaces[iface][name]

    return get


def setter(conn, sender, path, iface, name, value):
    return True


conn = Gio.DBusConnection.new_for_address_sync(
    address,
    Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION,
    None,
    None,
)
for path, interfaces in OBJECTS.items():
    for info in Gio.DBusNodeInfo.new_for_xml(xml(interfaces)).interfaces:
        conn.register_object(path, info, call, getter(interfaces), setter)
Gio.bus_own_name_on_connection(
    conn, "org.freedesktop.NetworkManager", Gio.BusNameOwnerFlags.NONE, None, None
)
GLib.MainLoop().run()
