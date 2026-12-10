#!/usr/bin/env python3
"""A stand-in systemd for tests/task-manager-services.sh: org.freedesktop.systemd1
on the session bus, with a handful of .service units in the states Services
has to tell apart, and the signals systemd sends when one is started.

    fake-systemd.py <folder for the unit files that aren't loaded>

Units: web (running, enabled), broken (failed with exit code 3), db
(stopped, disabled; starting it sends JobNew, PropertiesChanged and
JobRemoved as systemd does), refuse (starting it is refused), static-ran
and static-never (static; only the first has run), timer-run (started by a
timer), masked, notfound, a template, and offline (an enabled unit file that
isn't loaded). static-ran starts 1.5 s after Subscribe as if from a
terminal: only PropertiesChanged tells of it.

passing.service is loaded only while something reads it, as systemd loads
a unit by its path and lets it go at once: it is announced 0.5 s after
Subscribe, and reading it after that loads and announces it again. How
often it was loaded goes to <folder>/loads, which must stay low.
"""
import fnmatch
import os
import sys
import time

from gi.repository import Gio, GLib

folder = sys.argv[1]

XML = """
<node>
  <interface name="org.freedesktop.systemd1.Manager">
    <method name="ListUnitsByPatterns"><arg type="as" direction="in"/><arg type="as" direction="in"/><arg type="a(ssssssouso)" direction="out"/></method>
    <method name="ListUnitFilesByPatterns"><arg type="as" direction="in"/><arg type="as" direction="in"/><arg type="a(ss)" direction="out"/></method>
    <method name="Subscribe"/>
    <method name="Unsubscribe"/>
    <method name="Reload"/>
    <method name="StartUnit"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="o" direction="out"/></method>
    <method name="StopUnit"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="o" direction="out"/></method>
    <method name="RestartUnit"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="o" direction="out"/></method>
    <method name="KillUnit"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="i" direction="in"/></method>
    <method name="EnableUnitFiles"><arg type="as" direction="in"/><arg type="b" direction="in"/><arg type="b" direction="in"/><arg type="b" direction="out"/><arg type="a(sss)" direction="out"/></method>
    <method name="DisableUnitFiles"><arg type="as" direction="in"/><arg type="b" direction="in"/><arg type="a(sss)" direction="out"/></method>
    <signal name="JobNew"><arg type="u"/><arg type="o"/><arg type="s"/></signal>
    <signal name="JobRemoved"><arg type="u"/><arg type="o"/><arg type="s"/><arg type="s"/></signal>
    <signal name="UnitNew"><arg type="s"/><arg type="o"/></signal>
    <signal name="UnitRemoved"><arg type="s"/><arg type="o"/></signal>
    <signal name="Reloading"><arg type="b"/></signal>
  </interface>
  <interface name="org.freedesktop.systemd1.Unit">
    <property name="Description" type="s" access="read"/>
    <property name="LoadState" type="s" access="read"/>
    <property name="ActiveState" type="s" access="read"/>
    <property name="SubState" type="s" access="read"/>
    <property name="UnitFileState" type="s" access="read"/>
    <property name="StateChangeTimestamp" type="t" access="read"/>
    <property name="ActiveEnterTimestamp" type="t" access="read"/>
    <property name="InactiveExitTimestamp" type="t" access="read"/>
    <property name="TriggeredBy" type="as" access="read"/>
    <property name="Job" type="(uo)" access="read"/>
  </interface>
  <interface name="org.freedesktop.systemd1.Service">
    <property name="Result" type="s" access="read"/>
    <property name="ExecMainStatus" type="i" access="read"/>
    <property name="MainPID" type="u" access="read"/>
    <property name="MemoryCurrent" type="t" access="read"/>
  </interface>
</node>
"""
info = Gio.DBusNodeInfo.new_for_xml(XML)
MANAGER, UNIT, SERVICE = info.interfaces
NO_MEMORY = 2**64 - 1
NOW = int(time.time() * 1e6)


def unit(description, load="loaded", active="inactive", sub="dead", file="disabled", since=0, ran=False,
         triggered=(), result="success", status=0, pid=0, memory=NO_MEMORY):
    return {
        "Description": description, "LoadState": load, "ActiveState": active, "SubState": sub,
        "UnitFileState": file, "StateChangeTimestamp": since, "ActiveEnterTimestamp": NOW if ran else 0,
        "InactiveExitTimestamp": NOW if ran else 0, "TriggeredBy": list(triggered), "Result": result,
        "ExecMainStatus": status, "MainPID": pid, "MemoryCurrent": memory, "Job": 0,
    }


UNITS = {
    "web.service": unit("Web server", active="active", sub="running", file="enabled", since=NOW - 10**9, ran=True,
                        pid=1234, memory=50 * 1048576),
    "broken.service": unit("Broken thing", active="failed", sub="failed", file="enabled", since=NOW - 10**8,
                           ran=True, result="exit-code", status=3),
    "db.service": unit("Database"),
    "refuse.service": unit("Refuses to start"),
    "static-ran.service": unit("Ran once", file="static", ran=True, since=NOW - 10**7),
    "static-never.service": unit("Never ran", file="static"),
    "timer-run.service": unit("Started by a timer", triggered=["timer-run.timer"]),
    "masked.service": unit("Masked", load="masked", file="masked"),
    "notfound.service": unit("", load="not-found", file=""),
    "passing.service": unit("Loaded for a moment", file=""),
}
TRANSIENT = "passing.service"
loaded = {n for n in UNITS if n != TRANSIENT}
loads = [0]
os.makedirs(folder, exist_ok=True)
offline_path = os.path.join(folder, "offline.service")
with open(offline_path, "w") as f:
    f.write("[Unit]\nDescription=Offline thing\n\n[Service]\nExecStart=/bin/true\n\n[Install]\nWantedBy=default.target\n")
FILES = {
    "web.service": "enabled", "broken.service": "enabled", "db.service": "disabled", "refuse.service": "disabled",
    "static-ran.service": "static", "static-never.service": "static", "timer-run.service": "disabled",
    "masked.service": "masked", "getty@.service": "disabled", "offline.service": "enabled",
}


def path_of(name):
    out = ""
    for i, c in enumerate(name.encode()):
        ch = chr(c)
        if ch.isascii() and (ch.isalpha() or (ch.isdigit() and i > 0)):
            out += ch
        else:
            out += "_%02x" % c
    return "/org/freedesktop/systemd1/unit/" + out


PATHS = {path_of(n): n for n in UNITS}
jobs = [0]


def emit(signal, sig, args, path="/org/freedesktop/systemd1", iface="org.freedesktop.systemd1.Manager"):
    conn.emit_signal(None, path, iface, signal, GLib.Variant(sig, args))


def changed(name, iface, props):
    u = UNITS[name]
    values = {}
    for k, v in props.items():
        u[k] = v
        values[k] = variant(k, v)
    emit("PropertiesChanged", "(sa{sv}as)", (iface, values, []), path_of(name), "org.freedesktop.DBus.Properties")


TYPES = {"StateChangeTimestamp": "t", "ActiveEnterTimestamp": "t", "InactiveExitTimestamp": "t", "TriggeredBy": "as",
         "ExecMainStatus": "i", "MainPID": "u", "MemoryCurrent": "t"}


def variant(key, value):
    if key == "Job":
        return GLib.Variant("(uo)", (value, f"/org/freedesktop/systemd1/job/{value}" if value else "/"))
    return GLib.Variant(TYPES.get(key, "s"), value)


def start_job(name, then):
    jobs[0] += 1
    job = jobs[0]
    jpath = f"/org/freedesktop/systemd1/job/{job}"
    emit("JobNew", "(uos)", (job, jpath, name))

    def finish():
        then()
        emit("JobRemoved", "(uoss)", (job, jpath, name, "done"))
        return False
    GLib.timeout_add(100, finish)
    return jpath


def manager_call(conn, sender, path, iface, method, params, invocation):
    args = params.unpack()
    if method == "ListUnitsByPatterns":
        out = []
        for name, u in UNITS.items():
            if name not in loaded or (args[1] and not any(fnmatch.fnmatchcase(name, p) for p in args[1])):
                continue
            out.append((name, u["Description"], u["LoadState"], u["ActiveState"], u["SubState"], "", path_of(name),
                        0, "", "/"))
        invocation.return_value(GLib.Variant("(a(ssssssouso))", (out,)))
    elif method == "ListUnitFilesByPatterns":
        out = [(offline_path if n == "offline.service" else "/usr/lib/systemd/user/" + n, s) for n, s in FILES.items()]
        invocation.return_value(GLib.Variant("(a(ss))", (out,)))
    elif method == "Subscribe":
        invocation.return_value(None)

        GLib.timeout_add(500, lambda: load(TRANSIENT) and False)

        # Someone starts static-ran.service from a terminal: no job of
        # Services', only the unit's PropertiesChanged.
        def elsewhere():
            changed("static-ran.service", "org.freedesktop.systemd1.Unit",
                    {"ActiveState": "active", "SubState": "running", "StateChangeTimestamp": int(time.time() * 1e6)})
            return False
        GLib.timeout_add(1500, elsewhere)
    elif method == "Unsubscribe":
        invocation.return_value(None)
    elif method == "Reload":
        emit("Reloading", "(b)", (True,))
        emit("Reloading", "(b)", (False,))
        invocation.return_value(None)
    elif method in ("StartUnit", "RestartUnit"):
        name = args[0]
        if name == "refuse.service":
            invocation.return_dbus_error("org.freedesktop.systemd1.UnitMasked", "Unit refuse.service is masked.")
            return
        if name not in UNITS:
            invocation.return_dbus_error("org.freedesktop.systemd1.NoSuchUnit", f"Unit {name} not found.")
            return

        def started():
            changed(name, "org.freedesktop.systemd1.Unit",
                    {"ActiveState": "active", "SubState": "running", "StateChangeTimestamp": int(time.time() * 1e6),
                     "ActiveEnterTimestamp": int(time.time() * 1e6)})
            changed(name, "org.freedesktop.systemd1.Service", {"MainPID": 4321})
        invocation.return_value(GLib.Variant("(o)", (start_job(name, started),)))
    elif method == "StopUnit":
        name = args[0]

        def stopped():
            changed(name, "org.freedesktop.systemd1.Unit",
                    {"ActiveState": "inactive", "SubState": "dead", "StateChangeTimestamp": int(time.time() * 1e6)})
            changed(name, "org.freedesktop.systemd1.Service", {"MainPID": 0})
        invocation.return_value(GLib.Variant("(o)", (start_job(name, stopped),)))
    elif method == "EnableUnitFiles":
        for name in args[0]:
            FILES[name] = "enabled"
            if name in UNITS:
                UNITS[name]["UnitFileState"] = "enabled"
        invocation.return_value(GLib.Variant("(ba(sss))", (True, [])))
    elif method == "DisableUnitFiles":
        for name in args[0]:
            FILES[name] = "disabled"
            if name in UNITS:
                UNITS[name]["UnitFileState"] = "disabled"
        invocation.return_value(GLib.Variant("(a(sss))", ([],)))
    else:
        invocation.return_dbus_error("org.freedesktop.DBus.Error.UnknownMethod", method)


def load(name):
    if name in loaded:
        return
    loaded.add(name)
    loads[0] += 1
    with open(os.path.join(folder, "loads"), "w") as f:
        f.write(str(loads[0]))
    emit("UnitNew", "(so)", (name, path_of(name)))

    def let_go():
        loaded.discard(name)
        emit("UnitRemoved", "(so)", (name, path_of(name)))
        return False
    GLib.idle_add(let_go, priority=GLib.PRIORITY_HIGH)


def unit_get(conn, sender, path, iface, prop):
    name = PATHS.get(path)
    if name is None:
        return None
    load(name)
    return variant(prop, UNITS[name][prop])


conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
conn.register_object("/org/freedesktop/systemd1", MANAGER, manager_call, None, None)
for p in PATHS:
    conn.register_object(p, UNIT, None, unit_get, None)
    conn.register_object(p, SERVICE, None, unit_get, None)
Gio.bus_own_name_on_connection(conn, "org.freedesktop.systemd1", Gio.BusNameOwnerFlags.NONE, None, None)
GLib.MainLoop().run()
