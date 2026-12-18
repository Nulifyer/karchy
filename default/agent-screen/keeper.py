#!/usr/bin/env python3
"""Keeps one agent's screen: starts sway with no monitor, a session bus of its
own and the pointer and keyboard, then answers `karchy agent screen` commands
on a socket until it is stopped, idle for too long, or systemd ends it.

Run by karchy-agent-screen as the user unit karchy-agent-<screen>.service, in
the folder $XDG_RUNTIME_DIR/karchy-agent-screen/<screen>:

  info.json   who started it, when, and the idle limit
  state.json  its windows and when it closes by itself, for the bar's panel
  env.json    the environment the screen was started from
  control     the socket the commands come through
  rt/         the XDG_RUNTIME_DIR of the screen's programs (Wayland, bus)
  tmp         their TMPDIR, a link into the cache folder
  settings    copied: the programs have a copy of the person's settings
              (layer.py); own: a home of their own, as asked; fresh: one of
              their own, since this computer can't make the copy

Pictures, logs and profiles are in ~/.cache/karchy-agent-screens/<screen>.
"""

import json
import os
import re
import select
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))

import apps
import items
import keys
import picture
import recording
from sway import Sway, SwayError, events
from wayland import Capture, Connection, Input, LEFT, MIDDLE, RIGHT, WaylandError

HERE = Path(__file__).resolve().parent
WIDTH, HEIGHT = 1280, 720
X11_DIR = Path("/tmp/.X11-unix")
SETTLE = 0.25           # seconds a window gets to open or close after an action
STILL, DRAWING = 1.5, 8  # a new window is drawn once still this long; it gets this long at most
LOOK_STILL, LOOK_MOST = 0.75, 5  # the same for the look after an action (--look)
MAX_CLICKS = 1000
BUTTONS = {"left": LEFT, "right": RIGHT, "middle": MIDDLE}
# Services that would answer for the person's desktop or write to their home
# a second time: nothing on the screen starts them.
MASKED = ("org.freedesktop.secrets", "org.gnome.keyring", "org.freedesktop.impl.portal.Secret", "org.kde.kwalletd5",
          "org.kde.kwalletd6", "org.freedesktop.Notifications", "org.freedesktop.impl.portal.desktop.karchy",
          "org.freedesktop.impl.portal.desktop.hyprland", "org.gnome.evolution.dataserver.Sources5",
          "org.freedesktop.Tracker3.Miner.Files", "org.freedesktop.LocalSearch3")


class Refused(Exception):
    """A message (a key of en/cli.json and its arguments) and an exit status."""

    def __init__(self, key, *args, status=1):
        super().__init__(key)
        self.key, self.args_, self.status = key, [str(a) for a in args], status


# ---- The desktop's X11 displays

def locked(number):
    """Whether an X11 display's lock is one sway passes over: a running
    process holds it, or it says nothing sway can read. It is ten digits and
    a byte more, a newline from Xorg and a NUL from wlroots."""
    try:
        text = Path(f"/tmp/.X{number}-lock").read_bytes()
    except FileNotFoundError:
        return False
    except OSError:
        return True
    pid = re.fullmatch(rb"\s*([0-9]+)[\s\0]?", text)
    if not pid:
        return True
    try:
        os.kill(int(pid[1]), 0)
    except ProcessLookupError:
        return False
    except (OSError, OverflowError):
        pass
    return True


def answers(address):
    with socket.socket(socket.AF_UNIX) as probe:
        probe.settimeout(0.5)
        try:
            probe.connect(address)
            return True
        except OSError:
            return False


def check_x11():
    """sway takes the first X11 display without a valid lock and deletes the
    socket it finds there. A display in use whose lock file is missing would
    lose its socket, and no X11 app could open on it again. Refuse then."""
    for number in range(33):
        path = X11_DIR / f"X{number}"
        for _ in range(5):
            if locked(number) or not (answers(str(path)) or answers(f"\0{path}")):
                break
            # Xwayland starting again makes its lock anew; look twice.
            time.sleep(0.2)
        if locked(number):
            continue
        if answers(str(path)) or answers(f"\0{path}"):
            raise Refused("agentScreen.x11Unlocked", f":{number}", f"/tmp/.X{number}-lock")
        return number
    raise Refused("agentScreen.x11Full")


# ---- The screen

class Screen:
    def __init__(self, folder):
        self.folder = Path(folder)
        self.info = json.loads((self.folder / "info.json").read_text())
        self.name = self.info["name"]
        self.files = Path(self.info["files"])
        self.runtime = self.folder / "rt"
        self.base = json.loads((self.folder / "env.json").read_text())
        self.env = {}
        self.children = []      # (what, Popen): the screen itself
        self.programs = []      # {name, process, log, windows}: what `open` started
        self.used = time.monotonic()
        self.busy = 0
        self.working = threading.Lock()
        self.telling, self.told = threading.Lock(), None
        self.changed = threading.Condition()
        self.last_windows = {}
        self.recording = None   # the one `record start` began
        self.recorded = None    # the last one: its facts, and where time 0 is
        self.count = 0
        self.numbers = {}       # an item's number, by what makes it that item
        self.listed = {}        # each numbered item as a list last saw it
        self.reason = None
        self.enter = []         # what puts a command into the copy of the settings

    # ---- starting

    def start(self):
        self.runtime.mkdir(mode=0o700)
        for name in ("pictures", "logs", "profiles", "tmp"):
            (self.files / name).mkdir(parents=True, exist_ok=True)
        (self.folder / "tmp").symlink_to(self.files / "tmp")
        home = self.base.get("HOME") or str(Path.home())
        own = {
            "XDG_RUNTIME_DIR": str(self.runtime), "TMPDIR": str(self.folder / "tmp"), "HOME": home,
            "DBUS_SESSION_BUS_ADDRESS": f"unix:path={self.runtime}/bus", "SWAYSOCK": str(self.runtime / "sway.sock"),
            "XDG_CURRENT_DESKTOP": "karchy-agent", "XDG_SESSION_TYPE": "wayland", "KARCHY_AGENT_SCREEN": self.name, "KARCHY_AGENT_BIN": str(self.folder / "bin"),
            "DCONF_PROFILE": str(self.folder / "dconf-profile"), "GVFS_DISABLE_FUSE": "1", "GTK_USE_PORTAL": "0",
            "QT_LINUX_ACCESSIBILITY_ALWAYS_ON": "1", "QT_ACCESSIBILITY": "1", "ACCESSIBILITY_ENABLED": "1",
            # The other one, dbus-broker, starts services through the person's systemd.
            "ATSPI_DBUS_IMPLEMENTATION": "dbus-daemon",
            "GDK_BACKEND": "wayland,x11,*", "QT_QPA_PLATFORM": "wayland;xcb", "ELECTRON_OZONE_PLATFORM_HINT": "wayland",
            "MOZ_ENABLE_WAYLAND": "1", "_JAVA_AWT_WM_NONREPARENTING": "1", "BREAKPAD_DUMP_LOCATION": str(self.files / "tmp"), "XCURSOR_SIZE": "24",
            "XDG_DATA_DIRS": f"{self.folder}/data:" + (self.base.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"),
        }
        settings = "own" if self.info.get("tempHome") else "copied" if self.copy_settings(home) else "fresh"
        (self.folder / "settings").write_text(settings)
        self.info["tempHome"] = settings != "copied"
        if self.info.get("tempHome"):
            temp = self.files / "home"
            temp.mkdir()
            own["HOME"] = str(temp)
            for name in ("XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME"):
                self.base.pop(name, None)
        if not self.info.get("gpu"):
            own.update({"GSK_RENDERER": "cairo", "LIBGL_ALWAYS_SOFTWARE": "1", "WEBKIT_DISABLE_DMABUF_RENDERER": "1"})
        if self.info.get("sound"):
            outer = os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
            for name in ("pipewire-0", "pipewire-0-manager", "pulse"):
                if os.path.exists(f"{outer}/{name}"):
                    (self.runtime / name).symlink_to(f"{outer}/{name}")
        self.own = own
        self.env = apps.environment(self.base, own)
        self.write_dconf(home)
        # File pickers from GTK's portal: the other ones are about a desktop.
        portals = self.folder / "data/xdg-desktop-portal/karchy-agent-portals.conf"
        portals.parent.mkdir(parents=True)
        portals.write_text("[preferred]\ndefault=gtk\n")
        self.start_sway()
        self.start_bus()
        runner = f"{sys.executable} {HERE / 'run.py'}"
        apps.overrides(self.folder / "data/applications", self.folder / "bin", runner, apps.environment(self.base, {})["PATH"])
        self.connection = Connection(str(self.runtime / self.env["WAYLAND_DISPLAY"]))
        self.input = Input(self.connection, WIDTH, HEIGHT)
        self.capture = Capture(self.connection)
        self.reader = items.Reader(self.env, sys.executable, self.files / "logs/reader.log")
        self.sway = Sway(self.env["SWAYSOCK"])
        threading.Thread(target=events, args=(self.env["SWAYSOCK"], self.window_event), daemon=True).start()

    def copy_settings(self, home):
        """Start layer.py: whether it made the copy. Where a computer doesn't
        let a person make a namespace of their own, it can't."""
        log = open(self.files / "logs/layer.log", "ab")
        cache = Path(self.base.get("XDG_CACHE_HOME") or f"{home}/.cache")
        try:
            holder = subprocess.Popen([sys.executable, str(HERE / "layer.py"), home, str(self.files / "layer"), str(cache),
                                       str(self.files), f"{home}/.local/share/containers"],
                                      stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=log, cwd="/")
        except OSError:
            return False
        finally:
            log.close()
        said = holder.stdout.readline() if select.select([holder.stdout], [], [], 10)[0] else b""
        if said.strip() != b"ready":
            holder.kill()
            holder.wait()
            return False
        self.children.append(("layer", holder))
        self.enter = ["nsenter", f"--target={holder.pid}", "--user", "--mount", "--preserve-credentials"]
        return True

    def entered(self, argv, cwd):
        """argv as it runs in the copy of the settings, from cwd there."""
        return [*self.enter, f"--wd={cwd}", "--", *argv] if self.enter else argv

    def write_dconf(self, home):
        """The person's settings under a layer of this screen's own: two
        session buses that write one dconf file lose each other's changes.
        `shm` keeps the layer in this screen's runtime folder."""
        layers = ["service-db:shm/screen"]
        config = self.base.get("XDG_CONFIG_HOME") or f"{home}/.config"
        if not self.info.get("tempHome"):
            layers.append(f"file-db:{config}/dconf/user")
        try:
            layers += [line for line in Path("/etc/dconf/profile/user").read_text().split("\n") if line.startswith(("system-db:", "file-db:"))]
        except OSError:
            pass
        (self.folder / "dconf-profile").write_text("\n".join(layers) + "\n")

    def start_sway(self):
        config = self.folder / "sway.conf"
        ready = self.folder / "display"
        config.write_text(f"""default_border none
default_floating_border pixel 1
client.focused #808080 #808080 #ffffff #808080 #808080
client.focused_inactive #808080 #808080 #ffffff #808080 #808080
client.unfocused #808080 #808080 #ffffff #808080 #808080
focus_follows_mouse no
focus_on_window_activation focus
floating_maximum_size {WIDTH} x {HEIGHT}
output HEADLESS-1 resolution {WIDTH}x{HEIGHT} position 0 0 scale 1
workspace 1
exec sh -c 'printf "%s\\n%s\\n" "$DISPLAY" "$WAYLAND_DISPLAY" > "{ready}.new" && mv "{ready}.new" "{ready}"'
""")
        number = check_x11()
        env = {**self.env, "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_HEADLESS_OUTPUTS": "1"}
        env.pop("LIBGL_ALWAYS_SOFTWARE", None)
        if not self.info.get("gpu"):
            env["WLR_RENDERER"] = "pixman"
        # sway refuses to start where NVIDIA's own driver is loaded, whether it
        # draws with it or not, unless it is told to.
        # Outside the copy of the settings: wlroots wants /tmp/.X11-unix owned
        # by root or the person, and in there root is no one.
        self.spawn("sway", ["sway", "--unsupported-gpu", "-c", str(config)], env, copy=False)
        if not self.wait_until(ready.exists, 15):
            raise Refused("agentScreen.didNotStart", self.tail("sway"))
        display, wayland = ready.read_text().split("\n")[:2]
        self.own["WAYLAND_DISPLAY"] = wayland
        if display:
            self.own["DISPLAY"] = display
        self.env.update(self.own)
        self.display = display
        self.expected_display = f":{number}"

    def start_bus(self):
        services = self.folder / "services"
        services.mkdir()
        for name in MASKED:
            (services / f"{name}.service").write_text(f"[D-BUS Service]\nName={name}\nExec=/usr/bin/false\n")
        config = self.folder / "bus.conf"
        config.write_text(f"""<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:path={self.runtime}/bus</listen>
  <servicedir>{services}</servicedir>
  <standard_session_servicedirs/>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
""")
        self.spawn("bus", ["dbus-daemon", f"--config-file={config}", "--nofork", "--nopidfile", "--nosyslog"], self.env)
        if not self.wait_until((self.runtime / "bus").exists, 10):
            raise Refused("agentScreen.didNotStart", self.tail("bus"))
        # Programs describe their windows only once something asks for it.
        subprocess.run(["gdbus", "call", "--session", "--dest", "org.a11y.Bus", "--object-path", "/org/a11y/bus", "--method",
                        "org.freedesktop.DBus.Properties.Set", "org.a11y.Status", "IsEnabled", "<true>"],
                       env=self.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=15)

    def spawn(self, what, argv, env, copy=True):
        with open(self.files / f"logs/{what}.log", "ab") as log:
            process = subprocess.Popen(self.entered(argv, "/") if copy else argv, env=env, stdin=subprocess.DEVNULL, stdout=log, stderr=log, cwd="/")
        self.children.append((what, process))
        return process

    def wait_until(self, done, seconds):
        end = time.monotonic() + seconds
        while not done():
            if time.monotonic() > end or any(p.poll() is not None for _, p in self.children):
                return done()
            time.sleep(0.03)
        return True

    def tail(self, what, lines=15):
        try:
            return "\n".join((self.files / f"logs/{what}.log").read_text(errors="replace").strip().split("\n")[-lines:])
        except OSError:
            return ""

    # ---- windows

    def window_event(self, change, node):
        # Runs on the event thread, with a sway connection of its own.
        if change == "new":
            self.arrange_new(node)
        elif change == "close":
            self.show_something()
        self.write_state()
        with self.changed:
            self.changed.notify_all()

    def arrange_new(self, node):
        """A main window fills the screen: it gets a workspace of its own when
        another one is there already. A dialog stays with its window."""
        sway = Sway(self.env["SWAYSOCK"])
        try:
            windows = sway.windows()
            new = next((w for w in windows if w["id"] == node["id"]), None)
            if new and new["kind"] == "window" and any(
                    w["workspace"] == new["workspace"] and w["id"] != new["id"] and w["kind"] == "window" for w in windows):
                free = self.free_workspace(windows)
                sway.command(f"[con_id={new['id']}] move container to workspace {free}; workspace {free}; [con_id={new['id']}] focus")
        except SwayError:
            pass
        finally:
            sway.close()

    @staticmethod
    def free_workspace(windows):
        taken = {w["workspace"] for w in windows}
        return next(str(n) for n in range(1, 1000) if str(n) not in taken)

    def show_something(self):
        """After the last window of a workspace closed, show another one."""
        sway = Sway(self.env["SWAYSOCK"])
        try:
            windows, shown = sway.windows(), sway.focused_workspace()
            if windows and not any(w["workspace"] == shown for w in windows):
                sway.command(f"[con_id={windows[0]['id']}] focus")
        except SwayError:
            pass
        finally:
            sway.close()

    def window(self, words, windows=None):
        """The one window an id or words name."""
        windows = windows or self.sway.windows()
        if not words:
            focused = next((w for w in windows if w["focused"]), None)
            if not focused:
                raise Refused("agentScreen.noWindows", self.name)
            return focused
        if words.isdecimal() and any(w["id"] == int(words) for w in windows):
            return next(w for w in windows if w["id"] == int(words))
        wanted = words.lower().split()
        found = [w for w in windows if all(word in f"{w['app']} {w['title']}".lower() for word in wanted)]
        if not found:
            raise Refused("agentScreen.noWindowMatches", words, self.name)
        if len(found) > 1:
            raise Refused("agentScreen.windowsMatch", words, "\n".join(f"  {w['id']}  {w['app']}  {w['title']}" for w in found))
        return found[0]

    def after(self, action, settle=SETTLE):
        """Run an action; say which windows opened, closed or changed their
        title, and where the screen changed, so a click that did nothing
        shows without a picture."""
        before = {w["id"]: w for w in self.sway.windows()}
        self.capture.frame()
        pixels = bytes(self.capture.bytes())
        result = action() or {}
        end = time.monotonic() + settle
        with self.changed:
            while (left := end - time.monotonic()) > 0:
                self.changed.wait(left)
        now = {w["id"]: w for w in self.sway.windows()}
        result["opened"] = [self.shown(w) for i, w in now.items() if i not in before]
        result["closed"] = [self.shown(w) for i, w in before.items() if i not in now]
        result["retitled"] = [self.shown(w) for i, w in now.items() if i in before and w["title"] != before[i]["title"]]
        self.capture.frame()
        result["changed"] = picture.changed(pixels, bytes(self.capture.bytes()), WIDTH, HEIGHT)
        result["settle"] = settle
        return result

    @staticmethod
    def shown(window):
        return {k: window[k] for k in ("id", "app", "title", "kind", "x", "y", "width", "height", "focused", "visible", "pid")}

    # ---- commands

    def do_status(self, request):
        return self.status()

    def status(self):
        idle = self.info["idle"] * 60
        left = min(idle - (0 if self.busy else time.monotonic() - self.used), self.info["ends"] - time.time())
        windows = Sway(self.env["SWAYSOCK"])
        try:
            listed = [self.shown(w) for w in windows.windows()]
        finally:
            windows.close()
        return {**{k: self.info.get(k) for k in ("name", "chat", "folder", "started", "ends", "shared", "idle")},
                "secondsLeft": max(0, round(left)), "windows": listed, "display": self.display}

    def do_mayStop(self, request):
        return {}

    def do_windows(self, request):
        return {"windows": [self.shown(w) for w in self.sway.windows()]}

    def do_focus(self, request):
        window = self.window(request["window"])
        self.sway.command(f"[con_id={window['id']}] focus")
        time.sleep(0.1)
        return {"window": self.shown(self.window(str(window["id"])))}

    def do_close(self, request):
        window = self.window(request["window"])

        def act():
            self.sway.command(f"[con_id={window['id']}] kill")
            self.wait_windows(lambda ws: not any(w["id"] == window["id"] for w in ws), 3)
        result = self.after(act)
        # An app may ask about unsaved work first.
        result["stillOpen"] = any(w["id"] == window["id"] for w in self.sway.windows())
        result["window"] = self.shown(window)
        return result

    def do_arrange(self, request):
        windows = [w for w in self.sway.windows() if w["kind"] == "window"]
        chosen = [self.window(words) for words in request["windows"]] if request["windows"] else windows[:2]
        if len({w["id"] for w in chosen}) < 2:
            raise Refused("agentScreen.arrangeTwo", self.name)
        place = chosen[0]["workspace"]
        for w in chosen[1:]:
            self.sway.command(f"[con_id={w['id']}] move container to workspace {place}")
        self.sway.command(f"workspace {place}; [con_id={chosen[0]['id']}] focus")
        time.sleep(0.2)
        ids = {w["id"] for w in chosen}
        return {"windows": [self.shown(w) for w in self.sway.windows() if w["id"] in ids]}

    def wait_windows(self, done, seconds):
        end = time.monotonic() + seconds
        sway = Sway(self.env["SWAYSOCK"])
        try:
            while True:
                windows = sway.windows()
                found = done(windows)
                if found:
                    return found
                left = end - time.monotonic()
                if left <= 0:
                    return None
                with self.changed:
                    # A title changes without opening a window; look again then.
                    self.changed.wait(min(left, 1))
        finally:
            sway.close()

    def do_wait(self, request):
        """Until a window, an item or a text with these words is on the
        screen, or with `gone` until none is. It looks again each time the
        screen is drawn anew, and each second for a title."""
        wanted = request["words"].lower().split()
        gone = bool(request.get("gone"))
        end = time.monotonic() + request["seconds"]

        def fits(text):
            return all(w in text.lower() for w in wanted)
        while True:
            window = next((w for w in self.sway.windows() if fits(f"{w['app']} {w['title']}")), None)
            item = text = None
            if not window:
                listed = self.list_items()
                item = next((i for i in listed["items"] if fits(f"{i['role']} {i['name']} {i['value'] or ''}")), None)
                text = None if item else next((x for x in listed["texts"] if fits(x)), None)
            if bool(window or item or text) != gone:
                return {"window": window and self.shown(window), "item": item, "text": text, "gone": gone}
            left = end - time.monotonic()
            if left <= 0:
                raise Refused("agentScreen.stillThere" if gone else "agentScreen.waitedInVain", request["words"], request["seconds"])
            self.capture.frame(damaged=True, timeout=min(left, 1))

    def do_open(self, request):
        """Start a program and wait for its window on this screen."""
        argv, label = request["argv"], request["label"]
        env = apps.environment(request.get("env") or self.base, self.own)
        if self.info.get("tempHome"):
            for name in ("XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME"):
                env.pop(name, None)
        argv, kind = apps.prepare(argv, env, self.files / "profiles")
        self.count += 1
        self.input.act()
        log = self.files / "logs" / f"{self.count:02d}-{re.sub(r'[^A-Za-z0-9._-]', '-', label)[:40]}.log"
        windows = self.sway.windows()
        before = {w["id"] for w in windows}
        if request["wait"]:
            # An empty workspace, so the window opens at its full size.
            self.sway.command(f"workspace {self.free_workspace(windows)}")
        cwd = request.get("cwd") or env["HOME"]
        try:
            if self.enter:
                # nsenter would start, and the program not.
                program = argv[apps.program_of(argv)]
                if not shutil.which(os.path.join(cwd, program) if "/" in program else program, path=env.get("PATH")):
                    raise FileNotFoundError(2, os.strerror(2))
            with open(log, "wb") as out:
                process = subprocess.Popen(self.entered(argv, cwd), env=env, cwd="/" if self.enter else cwd,
                                           stdin=subprocess.DEVNULL, stdout=out, stderr=out, start_new_session=True)
        except OSError as error:
            self.show_something()
            raise Refused("agentScreen.cantRun", argv[apps.program_of(argv)], error.strerror)
        program = {"name": label, "process": process, "log": str(log), "kind": kind, "window": None}
        self.programs.append(program)
        if not request["wait"]:
            return {"log": str(log), "pid": process.pid, "window": None}
        started = time.monotonic()
        end = started + request["seconds"]
        gone = None

        def handed(window):
            """A window of the copy this program passed itself to, once it ended well."""
            return gone is not None and kind and not process.returncode and any(
                p["kind"] == kind and started_by(window["pid"], p["process"].pid) for p in self.programs[:-1])
        while True:
            now = time.monotonic()
            found = self.wait_windows(lambda ws: [w for w in ws if w["id"] not in before and (self.opened_by(w, program, now - started > 2) or handed(w))],
                                      min(0.5, max(0, end - now)))
            if found:
                time.sleep(SETTLE)
                found = [w for w in self.sway.windows() if w["id"] == found[0]["id"]]
            if found:
                break
            if process.poll() is not None and gone is None:
                # A launcher may leave its program behind; give that a moment.
                gone = time.monotonic() + (0 if process.returncode else 4)
            if gone and kind and not process.returncode:
                # The program passed it to its copy already open here.
                again = [p for p in self.programs[:-1] if p["kind"] == kind and p["name"] == label and p["window"]]
                window = again and next((w for w in self.sway.windows() if w["pid"] == again[-1]["window"]["pid"] and w["id"] in before), None)
                if window:
                    self.sway.command(f"[con_id={window['id']}] focus")
                    program["window"] = window
                    return {"log": str(log), "pid": window["pid"], "window": self.shown(window), "already": True}
            if time.monotonic() >= end or gone is not None and time.monotonic() >= gone:
                self.show_something()
                raise Refused("agentScreen.noWindowOpened", label, self.log_text(log) or "-", str(log),
                              status=1)
        window = program["window"] = found[0]
        drawn = self.drawn()
        return {"log": str(log), "pid": process.pid, "window": self.shown(window),
                "profile": kind is not None, "drawn": drawn}

    def drawn(self, still=STILL, most=DRAWING):
        """Wait until nothing on the screen has changed for `still` seconds:
        an app may draw a dialog into its window seconds after the window
        came. A blinking text cursor or a spinner doesn't count. Whether it
        got still within `most` seconds."""
        end = time.monotonic() + most
        quiet = time.monotonic()
        self.capture.frame()
        before = bytes(self.capture.bytes())
        while True:
            now = time.monotonic()
            if now >= quiet + still:
                return True
            if now >= end:
                return False
            if self.capture.frame(damaged=True, timeout=min(quiet + still, end) - now):
                pixels = bytes(self.capture.bytes())
                box = picture.changed(before, pixels, WIDTH, HEIGHT)
                before = pixels
                if box and (box[2] * box[3] > 640 or max(box[2], box[3]) > 48):
                    quiet = time.monotonic()

    def opened_by(self, window, program, late):
        """Whether a new window is this program's. One that nothing on the
        screen owns is too, once it has had its time: a launcher that hands
        over to a service isn't its window's parent."""
        if program["kind"] == "office" and not window["app"]:
            return False  # LibreOffice's picture while it loads
        owner = next((p for p in reversed(self.programs) if started_by(window["pid"], p["process"].pid)), None)
        return owner is program or owner is None and late

    @staticmethod
    def log_text(path, lines=20):
        try:
            text = Path(path).read_text(errors="replace")
            return "\n".join(re.sub(r"[^\S\n\t]|[\x00-\x08\x0b-\x1f\x7f]", " ", text).rstrip().split("\n")[-lines:])
        except OSError:
            return ""

    def do_logs(self, request):
        return {"programs": [self.state_of(p, request["lines"]) for p in self.named(request.get("app"))]}

    def named(self, words):
        """What `open` started, or what of it has these words in its name."""
        if not words:
            return list(self.programs)
        found = [p for p in self.programs if words.lower() in p["name"].lower()]
        if not found:
            raise Refused("agentScreen.noSuchProgram", words, self.name)
        return found

    def state_of(self, program, lines):
        code = program["process"].poll()
        return {"name": program["name"], "log": program["log"], "running": code is None, "exitCode": code,
                "text": self.log_text(program["log"], lines)}

    def do_waitExit(self, request):
        """Wait for a program to end, the last one `open` started with these
        words. Other commands go on meanwhile, and the screen stays open."""
        if not self.programs:
            raise Refused("agentScreen.noPrograms", self.name)
        program = self.named(request.get("app"))[-1]
        try:
            program["process"].wait(request["seconds"])
        except subprocess.TimeoutExpired:
            raise Refused("agentScreen.stillRunsAfter", program["name"], request["seconds"], self.name)
        return {"program": self.state_of(program, request["lines"])}

    # ---- looking

    def do_screenshot(self, request):
        if isinstance(request.get("around"), int):
            item = self.item(request["around"])
            if not item["sure"]:
                raise Refused("agentScreen.itemUnsure", item["name"] or item["role"])
            request["around"] = list(items.middle(item["box"]))
        return picture.screenshot(self, request)

    # ---- items

    def do_items(self, request):
        if request.get("window"):
            window = self.window(request["window"])
            if not window["visible"]:
                self.sway.command(f"[con_id={window['id']}] focus")
                time.sleep(0.3)
        only = request.get("window") and window["id"]
        listed = self.list_items(only)
        if not listed["items"] and self.sway.windows():
            # A window that just came may not have drawn itself.
            time.sleep(0.5)
            listed = self.list_items(only)
        return listed

    def list_items(self, only=None):
        windows = [w for w in self.sway.windows() if w["visible"]]
        if not windows:
            return {"items": [], "hidden": 0, "hiddenWords": [], "partial": False, "problem": None, "texts": [], "windows": []}
        found, partial, error = items.collect(self, windows)
        texts = {w["id"]: w for w in windows}
        seen = [i for i in found if not items.hidden(i) and (i["role"] != "text" or i["source"] == "picture") and (only is None or i["window"] == only)]
        # What can't be clicked now, in words to search, so a search can say it is there.
        away = [f"{i['role']} {i['name']} {i['value']}" for i in found
                if i["role"] != "text" and items.hidden(i) is not None and (only is None or i["window"] == only)]
        for item in seen:
            self.listed[self.number(item)] = item
        return {"items": [self.shown_item(self.number(i), i, texts) for i in seen], "hidden": len(away), "hiddenWords": away,
                "partial": partial, "problem": error,
                "texts": [i["name"] for i in found if i["role"] == "text" and i["source"] == "app" and not items.hidden(i) and (only is None or i["window"] == only)],
                "windows": [self.shown(w) for w in windows]}

    @staticmethod
    def shown_item(number, item, windows):
        x, y = items.middle(item["box"]) if item["sure"] else (None, None)
        return {"number": number, "role": item["role"], "name": item["name"], "states": item["states"], "value": item["value"], "x": x, "y": y,
                "box": item["box"] if item["sure"] else None, "window": item["window"], "windowTitle": windows[item["window"]]["title"],
                "from": "picture" if item["source"] == "picture" else "measured" if item.get("measured") else "app"}

    def number(self, item):
        """An item keeps its number while the screen runs, so a number read
        from any list means that item. One the app can't name again (no
        key) is that item where it was, by the 16-pixel square of its middle."""
        key = item["key"]
        where = (tuple(key) if isinstance(key, list) else key) or (tuple(v // 16 for v in items.middle(item["box"])) if item["box"] else None)
        identity = (item["window"], item["role"], item["name"], item["source"], where)
        return self.numbers.setdefault(identity, len(self.numbers) + 1)

    def item(self, number):
        if not self.listed:
            raise Refused("agentScreen.noListYet", self.name)
        if number not in self.listed:
            raise Refused("agentScreen.noSuchItem", number)
        return self.listed[number]

    def find_again(self, item, again=True):
        """The item of an earlier list as it is now, or Refused with why it
        can't be clicked."""
        what = f"{item['role']} “{item['name']}”" if item["name"] else item["role"]
        window = next((w for w in self.sway.windows() if w["id"] == item["window"]), None)
        if not window:
            raise Refused("agentScreen.itemWindowGone", what)
        if not window["visible"]:
            self.sway.command(f"[con_id={window['id']}] focus")
            time.sleep(0.3)
        visible = [w for w in self.sway.windows() if w["visible"]]
        found, _, error = items.collect(self, visible, words=item["source"] == "picture" or not item["sure"] or bool(item.get("measured")) or item["toolkit"] == "Qt")
        if error:
            raise Refused("agentScreen.failed", error)
        here = [i for i in found if i["window"] == item["window"] and i["role"] == item["role"] and i["name"] == item["name"] and i["source"] == item["source"]]
        now = [i for i in here if i["key"] == item["key"]] if item["key"] else [i for i in here if items.overlaps(i["box"], item["box"])]
        # A program may make its things anew. One of that name is the one.
        if not now:
            if len(here) > 1:
                raise Refused("agentScreen.itemTwice", what, len(here))
            if not here:
                raise Refused("agentScreen.itemGone", what)
            now = here
        now = now[0]
        if "disabled" in now["states"]:
            raise Refused("agentScreen.itemDisabled", what)
        if now["clipped"]:
            raise Refused("agentScreen.itemScrolled", what)
        if now["covered"] or now["key"] and self.reader.ask({"look": now["key"], "under": True}).get("covered"):
            other = items.hidden_by(now, visible)
            raise Refused("agentScreen.itemCoveredBy", what, other["title"] or other["app"]) if other else Refused("agentScreen.itemCovered", what)
        if item["sure"] and not now["sure"] and again:
            # The picture was of a window still changing after the last click.
            time.sleep(0.4)
            return self.find_again(item, again=False)
        return now, what

    def do_clickItem(self, request):
        now, what = self.find_again(self.item(request["number"]))
        plain = request.get("button", "left") == "left" and not request.get("double") and request.get("times", 1) == 1 and not request.get("with")
        if not now["sure"]:
            def act():
                self.input.act()
                if not self.reader.ask({"press": now["key"]})["pressed"]:
                    raise Refused("agentScreen.itemUnsure", what)
                return {"pressed": True, "clicks": 1, "stopped": None, "x": None, "y": None}
            if not plain or now["role"] in ("field", "password", "slider", "number", "terminal"):
                raise Refused("agentScreen.itemUnsure", what)
            result = self.after(act)
        else:
            box = items.overlap(now["seen"], now["box"]) if now["seen"] and not now.get("measured") else now["box"]
            x, y = items.middle(box)

            def still():
                if not now["key"]:
                    return True
                new = self.reader.ask({"look": now["key"]})
                first.setdefault("at", new.get("box") and items.middle(new["box"]))
                return (not new.get("gone") and new["showing"] and "disabled" not in new["states"]
                        and bool(new["box"] and first["at"]) and items.inside(first["at"], new["box"]))
            first = {}
            still()
            result = self.after(lambda: self.click_at(min(max(x, 0), WIDTH - 1), min(max(y, 0), HEIGHT - 1), request, still))
        result.update(role=now["role"], name=now["name"], how="app" if result.get("pressed") else "click")
        return result

    # ---- pointer and keyboard

    def point(self, request, *names):
        points = []
        for x, y in zip(names[::2], names[1::2]):
            a, b = request[x], request[y]
            if not (0 <= a < WIDTH and 0 <= b < HEIGHT):
                raise Refused("agentScreen.outside", a, b, WIDTH, HEIGHT)
            points.append((a, b))
        return points

    def held(self, request):
        return [keys.parse(k, self.input.keymap)[0] for k in request.get("with") or []]

    def do_click(self, request):
        (x, y), = self.point(request, "x", "y")
        return self.after(lambda: self.click_at(x, y, request))

    def click_at(self, x, y, request, still=None):
        """Click, up to `times` times. A repeat stops when a window opens or
        closes, or when still() says the target has changed."""
        button, double, times = BUTTONS[request.get("button", "left")], request.get("double"), request.get("times", 1)
        modifiers = self.held(request)
        self.input.arrive(x, y)
        time.sleep(0.05)
        for code, mask in modifiers:
            self.input.hold(code, mask, True)
        sent, stopped = 0, None
        start = {w["id"] for w in self.sway.windows()}
        try:
            for sent in range(1, times + 1):
                for _ in range(2 if double else 1):
                    self.input.button(button, True)
                    time.sleep(0.025)
                    self.input.button(button, False)
                    time.sleep(0.02)
                if sent < times:
                    if {w["id"] for w in self.sway.windows()} != start:
                        stopped = "windows"
                        break
                    if still and not still():
                        stopped = "moved"
                        break
        finally:
            for code, mask in reversed(modifiers):
                self.input.hold(code, mask, False)
        return {"x": x, "y": y, "clicks": sent, "stopped": stopped}

    def do_drag(self, request):
        if "number" in request:
            # From an item, such as a splitter two pixels thin.
            now, what = self.find_again(self.item(request["number"]))
            if not now["sure"]:
                raise Refused("agentScreen.dragUnsure", what)
            request["x1"], request["y1"] = items.middle(now["box"])
        (x1, y1), (x2, y2) = self.point(request, "x1", "y1", "x2", "y2")

        def act():
            self.input.glide(x1, y1)
            time.sleep(0.08)
            self.input.button(LEFT, True)
            time.sleep(0.12)
            try:
                # Drag and drop starts only after a few pixels of movement.
                self.input.glide(x2, y2, steps=24, pause=0.016)
                time.sleep(0.15)
            finally:
                self.input.button(LEFT, False)
        return {**self.after(act), "x1": x1, "y1": y1}

    def do_scroll(self, request):
        (x, y), = self.point(request, "x", "y")
        way = request["way"]

        def act():
            self.input.glide(x, y)
            self.input.scroll(request["steps"] * (1 if way in ("down", "right") else -1), way in ("left", "right"))
        return self.after(act)

    def do_mouse(self, request):
        action = request["action"]

        def act():
            if "x" in request:
                (x, y), = self.point(request, "x", "y")
                self.input.glide(x, y, steps=12)
            if action != "move":
                self.input.button(BUTTONS[request["button"]], action == "down")
        return self.after(act)

    def do_type(self, request):
        def act():
            try:
                self.input.type(request["text"])
            except WaylandError as error:
                raise Refused("agentScreen.cantType", error)
            if request["enter"]:
                self.input.tap([28])
        return self.after(act)

    def do_key(self, request):
        try:
            combos = [keys.parse(k, self.input.keymap) for k in request["combos"]]
        except (keys.UnknownKey, WaylandError) as error:
            raise Refused("agentScreen.notAKey", error, status=2)

        def act():
            for combo in combos:
                if request["mode"] == "tap":
                    self.input.tap([code for code, _ in combo])
                    time.sleep(0.05)
                else:
                    for code, mask in combo:
                        self.input.hold(code, mask, request["mode"] == "hold")
        return self.after(act)

    # ---- recording

    def new_recording(self, seconds):
        if self.recording:
            raise Refused("agentScreen.alreadyRecording", self.name)
        if not recording.recorder():
            raise Refused("agentScreen.noRecorder")
        return recording.Recording(self.files / "recording-new", self.env, seconds)

    def keep_recording(self, seen, zero, pressed=None, marks=()):
        """Take the place of the last recording; its facts."""
        facts = recording.summary(seen, zero, pressed)
        folder = self.files / "recording"
        shutil.rmtree(folder, ignore_errors=True)
        (self.files / "recording-new").rename(folder)
        facts["commands"] = [{"at": round(at * 1000 - zero), "command": what} for at, what in marks]
        self.recorded = {"seen": seen, "facts": facts, "zero": zero}
        return facts

    def show_recording(self, request, start=None, end=None):
        """The sheet of the last recording, or of a part; a video if asked."""
        last, folder = self.recorded, self.files / "recording"
        result = recording.sheet(folder, last["seen"], last["facts"], last["zero"], picture.next_path(self), start, end)
        if request.get("save"):
            facts = last["facts"]
            result["saved"] = recording.video(folder, last["seen"], last["zero"], facts["start"] if start is None else start, facts["end"] if end is None else end,
                                              request["save"], request.get("slow", 1))
        return result

    def record_action(self, handler, request):
        """Run a command while recording: until the screen is still, or for an
        exact time. Repeated, each run is told on its own, and the last one
        that flashed is the recording that is kept."""
        how = request["record"]
        runs, result, opened = [], {}, {}
        for turn in range(how.get("repeat", 1)):
            before = {w["id"]: w for w in self.sway.windows()}
            making = self.new_recording(how["most"] + how.get("for", 0))
            try:
                self.input.acted = None
                began = time.monotonic()
                result = handler(request)
                zero = self.input.acted or began
                if "for" in how:
                    time.sleep(max(0, zero + how["for"] - time.monotonic()))
                    making.tell("stop")
                else:
                    making.tell(f"still {how['still']}")
                seen = making.finish()
            except BaseException:
                making.cancel()
                self.recorded = None
                raise
            now = {w["id"]: w for w in self.sway.windows()}
            opened = {i: w for i, w in now.items() if i not in before}
            result["opened"] = [self.shown(w) for w in opened.values()]
            result["closed"] = [self.shown(w) for i, w in before.items() if i not in now]
            pressed = (result["x"], result["y"]) if result.get("clicks") and result.get("x") is not None else None
            facts = self.keep_recording(seen, zero * 1000, pressed)
            facts.update(self.show_recording({}))
            if self.flashed(facts) or not any(self.flashed(r) for r in runs):
                kept = self.recorded
                shutil.rmtree(self.files / "recording-kept", ignore_errors=True)
                (self.files / "recording").rename(self.files / "recording-kept")
            runs.append(facts)
            if turn + 1 < how.get("repeat", 1) and not self.close_all(opened):
                break
        shutil.rmtree(self.files / "recording", ignore_errors=True)
        (self.files / "recording-kept").rename(self.files / "recording")
        self.recorded = kept
        result["recording"] = dict(kept["facts"])
        if how.get("save"):
            result["recording"]["saved"] = recording.video(self.files / "recording", kept["seen"], kept["zero"], kept["facts"]["start"],
                                                           kept["facts"]["end"], how["save"], how.get("slow", 1))
        if len(runs) > 1 or how.get("repeat", 1) > 1:
            result["runs"] = runs
            result["kept"] = runs.index(kept["facts"]) + 1
        return result

    @staticmethod
    def flashed(facts):
        return any(not f["pressed"] for f in facts["flashes"])

    def close_all(self, windows):
        """Close what a run opened, so that the next starts the same."""
        for i in windows:
            self.sway.command(f"[con_id={i}] kill")
        closed = not windows or self.wait_until(lambda: not {w["id"] for w in self.sway.windows()} & set(windows), 5)
        time.sleep(0.4)
        return bool(closed)

    def do_record(self, request):
        action = request["action"]
        if action == "start":
            self.recording = self.new_recording(recording.LONGEST)
            self.recording.began = time.monotonic()
            return {"seconds": recording.LONGEST}
        if action == "stop":
            making, self.recording = self.recording, None
            if not making:
                raise Refused("agentScreen.notRecording", self.name)
            making.tell("stop")
            seen = making.finish()
            facts = self.keep_recording(seen, making.began * 1000, marks=making.marks)
            return {"recording": {**facts, **self.show_recording(request)}}
        if action == "now":
            return {}   # only to record, which work() does
        if not self.recorded:
            raise Refused("agentScreen.noRecording", self.name)
        facts = self.recorded["facts"]
        start, end = request.get("from"), request.get("to")
        if start is not None and (start > facts["end"] or end < facts["start"]):
            raise Refused("agentScreen.outsideRecording", facts["start"], facts["end"])
        shown = self.show_recording(request, start, end)
        return {"recording": {**facts, **shown, "flashes": facts["flashes"] if start is None else recording.part(facts, start, end)}}

    # ---- serving

    def serve(self):
        server = socket.socket(socket.AF_UNIX)
        server.bind(str(self.folder / "control"))
        server.listen(16)
        self.write_state()
        notify(b"READY=1")
        threading.Thread(target=self.watch, daemon=True).start()
        while True:
            client, _ = server.accept()
            threading.Thread(target=self.answer, args=(client,), daemon=True).start()

    def answer(self, client):
        with client, client.makefile("rw") as stream:
            try:
                request = json.loads(stream.readline())
            except ValueError:
                return
            command = request.get("command", "")
            handler = getattr(self, f"do_{command}", None)
            try:
                if handler is None:
                    raise Refused("agentScreen.keeperOld", status=1)
                self.allow(request)
                if command == "status":
                    reply = handler(request)
                elif command == "waitExit":
                    reply = self.meanwhile(handler, request)
                else:
                    reply = self.work(handler, request)
            except Refused as refused:
                reply = {"error": refused.key, "args": refused.args_, "status": refused.status}
            except (WaylandError, SwayError, OSError, subprocess.SubprocessError) as error:
                reply = {"error": "agentScreen.failed", "args": [f"{type(error).__name__}: {error}"], "status": 1}
            except Exception as error:  # one bad command must not end the screen
                import traceback
                traceback.print_exc()
                reply = {"error": "agentScreen.failed", "args": [f"{type(error).__name__}: {error}"], "status": 1}
            try:
                stream.write(json.dumps(reply) + "\n")
                stream.flush()
            except OSError:
                pass

    def allow(self, request):
        """A screen belongs to the chat that started it; a person's terminal
        and the panel name no chat and may use any."""
        chat, owner = request.get("chat"), self.info.get("chat")
        if chat and owner and chat != owner and not self.info.get("shared") and request["command"] != "status":
            raise Refused("agentScreen.notYours", self.name, self.info.get("chatTitle") or owner)

    def meanwhile(self, handler, request):
        """Run a command beside the others: one that only waits."""
        self.busy += 1
        try:
            return handler(request)
        finally:
            self.busy -= 1
            self.used = time.monotonic()
            self.write_state()

    def work(self, handler, request):
        self.busy += 1
        try:
            with self.working:
                if self.recording and not request.get("record") and request["command"] not in ("record", "windows", "logs", "screenshot", "items"):
                    self.recording.marks.append((time.monotonic(), request.get("said") or request["command"]))
                reply = self.record_action(handler, request) if request.get("record") else handler(request)
                if request.get("look"):
                    reply["look"] = self.look()
                return reply
        finally:
            self.busy -= 1
            self.used = time.monotonic()
            self.write_state()

    def look(self):
        """What a screenshot gives, once the screen is still after an action."""
        still = self.drawn(LOOK_STILL, LOOK_MOST)
        return {**picture.screenshot(self, {}), "still": still, "most": LOOK_MOST, "items": self.list_items()}

    def write_state(self):
        """What the bar's panel shows of this screen. Written in place: a file
        put in its stead would lose the panel's watch on it."""
        with self.telling:
            try:
                sway = Sway(self.env["SWAYSOCK"])
                windows = [{"app": w["app"], "title": w["title"]} for w in sway.windows()]
                sway.close()
            except (OSError, SwayError):
                return  # the screen is closing
            closes = min(self.info["ends"], time.time() + self.info["idle"] * 60 - (time.monotonic() - self.used))
            # Rounded down: a fraction over 30 minutes would show as 31.
            text = json.dumps({"closes": int(closes), "windows": windows}).encode()
            if text != self.told:
                file = os.open(self.folder / "state.json", os.O_WRONLY | os.O_CREAT, 0o600)
                os.pwrite(file, text, 0)
                os.ftruncate(file, len(text))
                os.close(file)
                self.told = text

    def watch(self):
        """End the screen when it has been idle too long or lost a part."""
        limit = self.info["idle"] * 60
        while True:
            lost = next((what for what, p in self.children if p.poll() is not None), None)
            if lost:
                self.end("crashed")
            left = limit if self.busy else limit - (time.monotonic() - self.used)
            if left <= 0:
                self.end("idle")
            time.sleep(min(left, 2))

    def end(self, reason):
        (self.folder / "reason").write_text(reason)
        os._exit(0 if reason == "idle" else 1)


def started_by(pid, parent):
    """Whether a process is parent, its descendant, or in its session (a
    launcher that has ended leaves its program to systemd)."""
    try:
        if os.getsid(pid) == parent:
            return True
        while pid > 1:
            if pid == parent:
                return True
            pid = int(Path(f"/proc/{pid}/stat").read_text().rpartition(")")[2].split()[1])
    except (OSError, ValueError, IndexError):
        pass
    return False


def notify(message):
    address = os.environ.get("NOTIFY_SOCKET")
    if address:
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as sock:
            sock.sendto(message, "\0" + address[1:] if address[0] == "@" else address)


def main():
    folder = Path(sys.argv[1])
    screen = Screen(folder)
    signal.signal(signal.SIGTERM, lambda *_: os._exit(0))
    try:
        screen.start()
    except Refused as refused:
        (folder / "failed.json").write_text(json.dumps({"error": refused.key, "args": refused.args_}))
        sys.exit(1)
    except Exception as error:
        (folder / "failed.json").write_text(json.dumps({"error": "agentScreen.didNotStart", "args": [f"{type(error).__name__}: {error}\n{screen.tail('sway')}"]}))
        raise
    screen.serve()


if __name__ == "__main__":
    main()
