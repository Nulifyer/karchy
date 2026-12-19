#!/usr/bin/env python3
"""What tests/agent-screen-container.sh checks, inside its container:

  screens   start, list, stop and clean; whose screen it is; a program that
            opens no window; the file picker opens on the screen; a program's
            settings (dconf) stay on it; nothing is left running or on disk
  ends      a killed keeper, a killed sway, the idle and the total limit, a
            power cut's leftovers, links and read-only files, old pictures
  x11       a display in use without its lock is left alone, a locked one is
            passed over, a dead one is reused; six screens start at once
  input     clicks (double, right, held keys, many), drags, drag and drop,
            the wheel, exact text and key combinations, on Wayland and X11
  items     every kind of thing in GTK 3, GTK 4, libadwaita and Qt Quick used by
            its number, and refused where it can't be
  hard      names that repeat or are in other scripts, rows scrolled away,
            things under a dialog or in a window behind, things that leave
            while they are clicked, larger windows
  recording flashes of another colour of one brightness, in things that move
            and on a busy computer; none reported where there are none; a text
            cursor is no change; when it stops; runs compared; parts; videos
  pictures  whole, one window, a part, half size, every window, the last few;
            a copy in 3-byte pixels, as a --gpu screen gives on NVIDIA
  watching  the live view: a picture on a change only, the pointer in it, the
            newest one first, the screen's time untouched, nothing left behind

Usage: suite.py [part...]
"""

import concurrent.futures
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
RUN = Path(os.environ["XDG_RUNTIME_DIR"]) / "karchy-agent-screen"
FILES = Path.home() / ".cache/karchy-agent-screens"
PROBE = ["python3", str(HERE / "probe.py")]
passed = failed = 0


def check(name, got, want=True):
    global passed, failed
    if got == want:
        passed += 1
    else:
        failed += 1
        print(f"FAIL: {name}: got [{got}] want [{want}]", flush=True)


def run(*args, chat="chat-one", **env):
    values = {**os.environ, **env}
    values.pop("T3CODE_THREAD_ID", None)
    if chat:
        values["T3CODE_THREAD_ID"] = chat
    done = subprocess.run(["karchy-agent-screen", *map(str, args)], capture_output=True, text=True, env=values)
    done.said = (done.stdout + done.stderr).strip()
    return done


def ok(*args, **env):
    done = run(*args, **env)
    if done.returncode:
        raise SystemExit(f"FAIL: {' '.join(map(str, args))}: {done.said}")
    return done.stdout.strip()


def data(*args, **env):
    cut = args.index("--") if "--" in args else len(args)
    return json.loads(ok(*args[:cut], "--json", *args[cut:], **env))


def start(*args, **env):
    return ok("start", *args, **env)


def log(screen, number):
    return next((FILES / screen / "logs").glob(f"{number:02d}-*.log")).read_text()


def until(done, seconds=5):
    end = time.monotonic() + seconds
    while not done() and time.monotonic() < end:
        time.sleep(0.05)
    return bool(done())


def shell(screen, words):
    """Run a command line on a screen; what it printed."""
    reply = data("open", screen, "--no-wait", "--", "sh", "-c", f"{words}; echo done.")
    until(lambda: "done." in Path(reply["log"]).read_text())
    return Path(reply["log"]).read_text().replace("done.\n", "").strip()


MOTION = ["env", "QT_FORCE_STDERR_LOGGING=1", "/usr/lib/qt6/bin/qml", HERE / "motion.qml", "--"]


def flickers(facts):
    return [f["area"] for f in facts["flashes"] if not f["pressed"]]


def recording():
    panel, label = [0, 90, 366, 300], [23, 120, 134, 33]
    name = start()
    ok("open", name, "--", *MOTION, "flash")
    facts = data("click", name, 50, 38, "--record")["recording"]
    near = lambda a, b: all(abs(x - y) <= 2 for x, y in zip(a, b))
    check("a flash and a jump are found", [near(a, b) for a, b in zip(flickers(facts), [panel, label])], [True, True])
    check("with how long they lasted", [f["to"] - f["from"] < 60 for f in facts["flashes"]], [True] * len(facts["flashes"]))
    check("the button's pressed look is told apart", [f["pressed"] for f in facts["flashes"]], [True, False, False])
    check("it stops a second after the last change", facts["stopped"] == "still" and 950 <= facts["end"] - facts["lastChange"] < 1500)
    check("the click is time 0", 0 <= facts["firstChange"] < 150 and facts["start"] < 0)
    check("nine pictures, the flashes among them", len(facts["times"]) == 9 and {f["from"] for f in facts["flashes"][1:]} <= set(facts["times"]))
    check("of the part that changed", facts["shows"][2] < 600 and Path(facts["file"]).stat().st_size > 5000)

    cut = data("record", name, "show", f"{facts['flashes'][1]['from'] - 40}-{facts['flashes'][1]['to'] + 40}")["recording"]
    check("a part of it", (len(flickers(cut)), 2 <= len(cut["times"]) <= 9), (1, True))
    done = run("record", name, "show", "90000-91000")
    check("a part outside it is refused", (done.returncode, "goes from" in done.said), (1, True))
    for file, slow, seconds in (("a.mp4", 1, 2), ("b.gif", 5, 8)):
        data("record", name, "show", "--save", Path.home() / file, "--slow", slow)
        shown = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", Path.home() / file],
                                     capture_output=True, text=True).stdout or 0)
        long = (facts["end"] - facts["start"]) / 1000 * slow
        check(f"{file} plays {slow} times as long", abs(shown - long) < 0.4 and shown > seconds * 0.7)
    check("a video needs a video's name", run("record", name, "show", "--save", "/tmp/x.avi").returncode, 2)

    check("a screen where nothing happens", data("record", name, "--for", 2)["recording"]["changes"], 0)
    ok("record", name, "start")
    check("one recording at a time", run("click", name, 5, 5, "--record").returncode, 1)
    ok("click", name, 50, 38)
    ok("type", name, "secret")
    told = data("record", name, "stop")["recording"]
    check("a recording over several commands names them", [c["command"] for c in told["commands"]], ["click 50 38", "type"])
    check("and finds what they showed", [any(near(f, area) for f in flickers(told)) for area in (panel, label)], [True, True])
    check("no recording to stop", run("record", name, "stop").returncode, 1)
    check("only one is kept", sorted(p.name for p in (FILES / name).glob("recording*")), ["recording"])
    ok("stop", name)
    check("and it goes with the screen", (FILES / name / "recording").exists(), False)

    def seen(mode, seconds, shot=False):
        name = start()
        facts = data("open", name, "--record", "--for", seconds, "--", *MOTION, f"now-{mode}")["recording"]
        ok("stop", name)
        return facts
    for mode, seconds in (("clean", 3), ("fade", 3), ("ball", 3), ("spinner", 5), ("smooth", 9)):
        check(f"no flicker is made up: {mode}", flickers(seen(mode, seconds)), [])
    facts = seen("scroll", 9)
    check("a flash in 8 seconds of the whole screen moving", [a[2:] for a in flickers(facts)], [[1280, 26]])
    check("a light that goes on and off is one flicker", [f["times"] for f in seen("strobe", 3)["flashes"]], [5])
    burn = [subprocess.Popen(["sh", "-c", "while :; do :; done"]) for _ in range(2 * (os.cpu_count() or 4))]
    try:
        facts = seen("flash", 8)
    finally:
        for one in burn:
            one.kill()
    check("the faults are found while every processor is busy", [near(a, b) for a, b in zip(flickers(facts), [panel, label])], [True, True])

    name = start()
    began = time.monotonic()
    ok("open", name, "--", *MOTION, "caret")
    check("a blinking text cursor doesn't keep open waiting", time.monotonic() - began < 6)
    time.sleep(1)
    check("a blinking text cursor is no change", data("record", name, "--for", 3)["recording"]["changes"], 0)
    ok("stop", name)

    name = start()
    ok("open", name, "--", *MOTION, "load")
    check("open returns once the window has drawn what it loads", "Line 0 of the page" in [i["name"] for i in data("items", name)["items"]])
    ok("close", name, "motion")
    reply = data("open", name, "--record", "--repeat", 2, "--", *MOTION, "load")
    facts = reply["recording"]
    check("an app that loads: two changes and the pause between", (facts["changes"], 550 < facts["longestPause"][1] - facts["longestPause"][0] < 1000), (2, True))
    check("it waits 3 seconds for more", facts["stopped"] == "still" and facts["end"] - facts["lastChange"] >= 2950)
    check("each run is told", [r["changes"] for r in reply["runs"]], [2, 2])
    check("only the last one's window stays", len(data("windows", name)), 1)
    ok("stop", name)
    name = start()
    ok("open", name, "--", *MOTION, "second")
    reply = data("click", name, 50, 38, "--repeat", 3)
    check("a fault that comes and goes", [len(flickers(r)) for r in reply["runs"]], [0, 2, 0])
    check("its run is the one kept", (reply["kept"], len(flickers(data("record", name, "show")["recording"]))), (2, 2))
    ok("stop", name)

    name = start()
    # Not waited for: open would wait until the scrolling has stopped.
    ok("open", name, "--no-wait", "--", *MOTION, "now-scroll")
    until(lambda: data("windows", name))
    said = shell(name, "mkdir /tmp/small; mkfifo /tmp/end; sleep 20 >/tmp/end & /usr/lib/karchy-agent-screen/recorder record /tmp/small 20 300000 </tmp/end | tail -1; du -b /tmp/small/pictures")
    told = json.loads(said.splitlines()[0])
    check("it stops at its size", (told["stopped"], int(said.splitlines()[1].split()[0]) <= 300000), ("full", True))
    ok("stop", name)


def ours():
    """Programs of any screen that run."""
    found = subprocess.run(["pgrep", "-u", "u", "-a", "sway|Xwayland|dbus-daemon|python|foot"], capture_output=True, text=True).stdout
    return [line for line in found.splitlines() if "suite.py" not in line and "pgrep" not in line]


def left():
    return sorted(p.name for p in RUN.iterdir()) if RUN.exists() else []


def screens():
    # A screen copies the user's settings as they are when it starts.
    subprocess.run(["gsettings", "set", "org.gnome.desktop.interface", "font-name", "Mine 11"], check=True)
    time.sleep(0.3)
    name = start()
    check("a screen's name", bool(re.fullmatch(r"screen-[a-z0-9]{6}", name)))
    check("it is listed for its chat", [(s["name"], s["mine"]) for s in data("list")], [(name, True)])
    check("30 minutes are left", 1780 < data("list")[0]["secondsLeft"] <= 1800)
    check("items without a window", (run("items", name).returncode, data("items", name)["items"]), (0, []))
    check("another chat doesn't see it", data("list", chat="chat-two"), [])
    check("but with --all", [(s["name"], s["mine"]) for s in data("list", "--all", chat="chat-two")], [(name, False)])
    for verb in (["windows", name], ["stop", name], ["click", name, 5, 5]):
        done = run(*verb, chat="chat-two")
        check(f"another chat may not {verb[0]}", (done.returncode, "belongs to another chat" in done.said), (1, True))
    check("a terminal outside any chat may", run("windows", name, chat=None).returncode, 0)

    alone = data("open", "--", *PROBE)
    check("open without a screen starts one for the app", (alone["screen"] != name, alone["window"]["title"]), (True, "Probe main"))
    check("in this chat", alone["screen"] in [s["name"] for s in data("list")], True)
    ok("stop", alone["screen"])
    window = data("open", name, "--", *PROBE)["window"]
    check("open gives the window, filling the screen", [window[k] for k in ("title", "kind", "x", "y", "width", "height")],
          ["Probe main", "window", 0, 0, 1280, 720])
    done = run("open", name, "--", "sh", "-c", "echo broken >&2; exit 3")
    check("a program without a window fails with its output", (done.returncode, "broken" in done.said), (1, True))
    check("and is in the logs", [p["exitCode"] for p in data("logs", name)], [None, 3])
    ok("open", name, "--no-wait", "--", "sh", "-c", "sleep 1; echo finished; exit 4")
    check("wait --exit gives the end of the last one of that name", [data("wait", name, "--exit", "sh")[k] for k in ("exitCode", "text")], [4, "finished"])
    ok("open", name, "--no-wait", "--", "sleep", "20")
    check("and says when it runs on", run("wait", name, "--exit", "sleep", "--timeout", 1).returncode, 1)
    check("a program that isn't there", run("open", name, "--", "no-such-program").returncode, 1)
    # A shell stands in for the program the chat runs in: it has no chat id.
    host = subprocess.run(["sh", "-c", f'T3CODE_THREAD_ID=chat-one karchy-agent-screen open {name} -- sh -c "sleep 1"; true'],
                          capture_output=True, text=True, env={k: v for k, v in os.environ.items() if k != "T3CODE_THREAD_ID"})
    check("the program this chat runs in is refused", "runs this chat" in host.stderr, True)
    second = data("open", name, "--", *PROBE, "two")["window"]
    check("two windows side by side", sorted(w["width"] for w in data("arrange", name, "side-by-side")), [640, 640])
    check("words of both windows are refused", run("focus", name, "probe").returncode, 1)
    check("one by its title", data("focus", name, "main")["window"]["id"], window["id"])
    check("close", [w["id"] for w in data("close", name, "two")["closed"]], [second["id"]])
    def told():
        return json.loads((RUN / name / "state.json").read_text())
    check("the panel reads the windows that are left", until(lambda: [w["title"] for w in told()["windows"]] == ["Probe main"]))
    check("and when the screen closes", 1780 < told()["closes"] - time.time() <= 1800)
    check("wait gives up", run("wait", name, "nothing", "--timeout", 1).returncode, 1)

    data("open", name, "--", "python3", HERE / "picker.py")
    ok("click", name, 640, 300)
    check("a file picker opens on the screen", data("wait", name, "pick", "one", "--timeout", 15)["window"]["kind"], "dialog")

    read = "gsettings get org.gnome.desktop.interface font-name"
    check("the user's dconf settings are read", shell(name, read), "'Mine 11'")
    shell(name, "gsettings set org.gnome.desktop.interface font-name Theirs")
    check("a change is seen on the screen", shell(name, read), "'Theirs'")
    check("and not by the user", subprocess.run(read.split(), capture_output=True, text=True).stdout.strip(), "'Mine 11'")
    check("the user's saved passwords are out of reach", "NameHasNoOwner" in shell(
        name, "gdbus call --session --dest org.freedesktop.secrets --object-path / --method org.freedesktop.DBus.Peer.Ping 2>&1; echo NameHasNoOwner"))
    check("its runtime folder is its own", shell(name, "echo $XDG_RUNTIME_DIR"), str(RUN / name / "rt"))
    home = Path.home()
    (home / ".config").mkdir(exist_ok=True)
    (home / ".config/agent-mine").write_text("mine\n")
    (home / "work").mkdir(exist_ok=True)
    copied = start()
    check("its programs read the user's settings", shell(copied, "cat ~/.config/agent-mine"), "mine")
    said = shell(copied, "echo theirs > ~/.config/agent-mine; echo new > ~/.agent-new; echo made > ~/work/made; cat ~/.config/agent-mine ~/.agent-new")
    check("and change a copy of them", (said, (home / ".config/agent-mine").read_text(), (home / ".agent-new").exists()), ("theirs\nnew", "mine\n", False))
    check("the files outside hidden folders are the user's own", (home / "work/made").read_text(), "made\n")
    other = start("--shared", "--temp-home")
    check("a shared screen is open to another chat", run("windows", other, chat="chat-two").returncode, 0)
    check("a home of its own", shell(other, "echo $HOME; touch ~/made"), str(FILES / other / "home"))
    check("leaves the user's alone", (Path.home() / "made").exists(), False)
    ok("stop", other, name, copied)
    check("the copy of the settings goes", (FILES / copied).exists(), False)
    shutil.rmtree(home / "work")
    (home / ".config/agent-mine").unlink()
    check("every program has ended", ours(), [])
    check("no folder in the runtime folder", left(), [])
    check("a stopped screen says so", "is closed" in run("windows", name).said)
    check("stopping it again is fine", run("stop", name).returncode, 0)
    check("nothing is kept of a screen without pictures", (FILES / name).exists(), False)
    check("nothing stays mounted", " - fuse." in Path("/proc/self/mountinfo").read_text(), False)
    for args in (["click", "screen-aaaaaa"], ["bogus"], ["start", "--idle", "0"], ["start", "--idle", "999"], ["windows", "nope"]):
        check(f"wrong arguments: {args}", run(*args).returncode, 2)
    check("a screen that isn't there", run("windows", "screen-zzzzzz").returncode, 1)

    sys.path.insert(0, str(HERE.parents[1] / "default/agent-screen"))
    import apps
    profiles, fake = FILES / "profiles-test", FILES / "apps-test"

    def program(path, *files):
        path = fake / path
        for file in (path, *(path.parent / f for f in files)):
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_text("#!/bin/sh\n")
        path.chmod(0o755)
        return str(path)
    browser = program("browser/browser", "resources.pak")
    editor = program("editor/editor", "resources.pak", "resources/app/product.json")
    gecko = program("gecko/gecko", "omni.ja", "application.ini")
    office = program("office/program/soffice", "bootstraprc")
    check("a program's family is found by the files beside it", [apps.kind_of(p) for p in (browser, editor, gecko, office, "/bin/sh")],
          ["chromium", "editor", "firefox", "office", None])
    launcher = program("bin/launcher")
    Path(launcher).write_text(f'#!/bin/bash\nexec {editor} --flag "$@"\n')
    check("a script that starts one is of its family", apps.kind_of(launcher), "editor")
    Path(launcher).write_text(f'#!/bin/sh\nAPP={fake}/editor\nexec "$APP/editor" "$@"\n')
    check("also through the folder it names", apps.kind_of(launcher), "editor")
    Path(launcher).write_text('#!/bin/sh\nexec browser /usr/lib/app/app.asar "$@"\n')
    path = os.environ["PATH"]
    os.environ["PATH"] = f"{fake}/browser:{path}"
    check("or through the command it hands itself to", apps.kind_of(launcher), "chromium")
    os.environ["PATH"] = path
    argv = apps.prepare([editor, "."], {"PATH": "/nowhere"}, profiles)[0]
    check("an editor skips its first run, with extensions of its own", [a for a in argv if a.startswith(("--skip", "--ext", "--no-first"))],
          ["--skip-welcome", f"--extensions-dir={profiles}/editor/extensions"])
    argv = apps.prepare([editor, "--user-data-dir=/x", "."], {"PATH": "/nowhere"}, profiles)[0]
    check("but not in a profile of the caller's", [a for a in argv if a.startswith(("--skip", "--ext"))], [])
    argv = apps.prepare([browser], {"PATH": "/nowhere"}, profiles)[0]
    check("a browser skips its first run", [a for a in argv if a.startswith(("--skip", "--ext", "--no-first"))], ["--no-first-run"])
    apps.prepare([program("brave-origin/brave-origin", "resources.pak")], {"PATH": "/nowhere"}, profiles)
    check("Brave Origin's first-run question is answered in its new profile",
          json.loads((profiles / "brave-origin/Local State").read_text())["brave"]["origin"], {"free_tier_accepted": True})
    shutil.rmtree(profiles)
    shutil.rmtree(fake)


def ends():
    for what, how in (("keeper", ["pkill", "-9", "-f", "[k]eeper.py"]), ("sway", ["pkill", "-9", "-x", "sway"])):
        name = start()
        ok("open", name, "--", *PROBE)
        subprocess.run(how)
        check(f"a killed {what} closes the screen", until(lambda: not left() and not ours(), 10))
        check(f"a killed {what}: the reason", "A part of it stopped working" in run("windows", name).said)
    name = start(KARCHY_AGENT_SCREEN_LIMIT="5")
    ok("open", name, "--", *PROBE)
    check("the total limit", until(lambda: not left() and not ours(), 12))
    check("the total limit: the reason", "the longest a screen can" in run("windows", name).said)
    name = start("--idle", 1)
    check("the idle limit", until(lambda: not left() and not ours(), 70))
    check("the idle limit: the reason", "1 minute" in run("windows", name).said)

    mine = Path.home() / "mine"
    mine.mkdir(exist_ok=True)
    (mine / "file").write_text("keep")
    dead = FILES / "screen-aaaaaa"
    for folder in ("profiles/x", "pictures", "tmp"):
        (dead / folder).mkdir(parents=True)
    for picture in ("new.webp", "old.webp"):
        (dead / "pictures" / picture).write_text("x")
    os.utime(dead / "pictures/old.webp", (time.time() - 8 * 86400,) * 2)
    (dead / "link").symlink_to(mine)
    (dead / "profiles/x/link").symlink_to(mine)
    (FILES / "screen-bbbbbb").symlink_to(mine)
    name = start()
    check("a power cut's leftovers go, new pictures stay", sorted(str(p.relative_to(dead)) for p in dead.rglob("*")), ["pictures", "pictures/new.webp"])
    (FILES / name / "tmp/link").symlink_to(mine)
    locked = FILES / name / "tmp/read-only/deep"
    locked.mkdir(parents=True)
    (locked / "file").write_text("x")
    locked.chmod(0o500)
    locked.parent.chmod(0o500)
    ok("stop", name)
    check("read-only folders and links go", (FILES / name).exists(), False)
    check("never what a link leads to", (mine / "file").read_text(), "keep")
    (FILES / "screen-bbbbbb").unlink()
    ok("clean", "--all")
    check("clean --all", sorted(p.name for p in FILES.iterdir()), ["closed"])


def x11():
    folder = Path("/tmp/.X11-unix")
    folder.mkdir(exist_ok=True)
    path, lock = folder / "X0", Path("/tmp/.X0-lock")
    server = socket.socket(socket.AF_UNIX)
    server.bind(str(path))
    server.listen()
    done = run("start")
    check("a display in use without its lock: no screen", (done.returncode, "lock file" in done.said), (1, True))
    check("its socket is still there", path.exists())
    check("nothing is left of that start", (left(), ours()), ([], []))
    lock.write_text(f"{os.getpid():10d}\n")
    name = start()
    check("a locked display is passed over", shell(name, "echo $DISPLAY"), ":1")
    check("and kept", path.exists())
    ok("stop", name)
    check("also after the stop", (path.exists(), lock.exists()), (True, True))
    lock.unlink()
    server.close()
    name = start()
    check("a dead display is used again", shell(name, "echo $DISPLAY"), ":0")
    ok("stop", name)
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        names = list(pool.map(lambda _: start(), range(6)))
        displays = sorted(pool.map(lambda n: shell(n, "echo $DISPLAY"), names))
        check("six screens at once, a display each", displays, [f":{n}" for n in range(6)])
        list(pool.map(lambda n: ok("stop", n), names))
    check("and all are gone", (left(), ours()), ([], []))


def pointer():
    for backend in ("wayland", "x11"):
        name = start()
        ok("open", name, "--", "env", f"GDK_BACKEND={backend}", *PROBE)
        seen = 0

        def new():
            nonlocal seen
            time.sleep(0.15)
            lines = [x for x in log(name, 1).splitlines() if x and "WARN" not in x and "Gtk" not in x]
            found, seen = lines[seen:], len(lines)
            return found

        def said(what, got, want):
            check(f"{backend}: {what}", got, want)
        new()
        ok("click", name, 200, 100)
        said("a click", new(), ["press 1 200 100", "release 1 200 100"])
        time.sleep(0.5)
        ok("click", name, 200, 100, "--double", "--with", "ctrl+shift")
        said("a double click with keys held", [x for x in new() if x.startswith(("press", "double"))],
             ["press 1 200 100 shift ctrl", "press 1 200 100 shift ctrl", "double 1 200 100 shift ctrl"])
        ok("click", name, 200, 100, "--right")
        ok("click", name, 200, 100, "--middle")
        said("the other buttons", [x.split()[1] for x in new() if x.startswith("press")], ["3", "2"])
        ok("drag", name, 100, 50, 400, 200)
        drag = new()
        said("a drag", (drag[0], drag[-1], sum(x.startswith("dragging") for x in drag) > 15), ("press 1 100 50", "release 1 400 200", True))
        ok("drag", name, 600, 330, 600, 390)
        said("drag and drop", "dropped carried" in new(), True)
        ok("mouse", name, "move", 200, 100)
        ok("scroll", name, 200, 100, "down", 1)  # GTK 3 on X11 ignores the first
        new()
        ok("scroll", name, 200, 100, "down", 3)
        said("the wheel", len([x for x in new() if x.startswith("scroll")]), 3)
        ok("click", name, 300, 600)
        text = "Hello, World! ~`@#$%^&*()_+-={}[]|\\:;\"<>?,./ 'x é ü 你好 € ñ ß ø å ç 日本語 абвгдежзик x"
        ok("type", name, "--", text)
        time.sleep(0.3)
        said("text, exactly", new()[-1], f"text {text!r}")
        ok("key", name, "ctrl+a", "F5", "ctrl+shift+b")
        said("combinations", [x.split(" ", 1)[1] for x in new() if x.startswith("key") and "Control" not in x and "Shift" not in x],
             ["a ctrl", "F5", "B shift ctrl"])
        ok("key", name, "shift", "--hold")
        ok("click", name, 10, 10)
        ok("key", name, "shift", "--release")
        ok("click", name, 10, 10)
        said("a key held over a click", [x for x in new() if x.startswith("press")], ["press 1 10 10 shift", "press 1 10 10"])
        reply = data("click", name, 200, 100, "--times", 200)
        said("200 clicks", (reply["clicks"], sum(x.startswith("press") for x in new())), (200, 200))
        said("outside the screen", run("click", name, 1280, 5).returncode, 1)
        said("a key that isn't one", run("key", name, "ctrl+bogus").returncode, 2)
        ok("stop", name)


def size(path):
    return tuple(map(int, subprocess.run(["magick", "identify", "-format", "%w %h", path], capture_output=True, text=True).stdout.split()))


def formats():
    """A copy in the formats sway reads back in, as on a --gpu screen with
    NVIDIA's GL (BGR888), made into 4-byte pixels, blue first, without padding."""
    sys.path.insert(0, str(HERE.parents[1] / "default/agent-screen"))
    from wayland import Capture
    pixels = [(10, 20, 30), (40, 50, 60)]    # (red, green, blue) of a 2x1 screen
    want = b"".join(bytes((b, g, r, 255)) for r, g, b in pixels)
    for name, form, order in (("BGR888", 0x34324742, "rgb"), ("RGB888", 0x34324752, "bgr"), ("XBGR8888", 0x34324258, "rgbx")):
        capture = Capture.__new__(Capture)
        capture.width, capture.height, capture.form = 2, 1, form
        row = b"".join(bytes({"r": r, "g": g, "b": b, "x": 255}[c] for c in order) for r, g, b in pixels)
        capture.stride = len(row) + 4
        capture.pixels = row + b"\0" * 4
        check(f"a copy in {name} reads as 4-byte pixels", capture.bytes(), want)


def pictures():
    formats()
    name = start()
    out = Path("/tmp/pictures")
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir()
    check("an empty screen has nothing to show together", run("screenshot", name, "--all").returncode, 1)
    ok("open", name, "--", *PROBE)
    ok("open", name, "--", "python3", HERE / "picker.py")
    reply = data("screenshot", name)
    check("a whole picture in the screen's folder", (Path(reply["file"]).parent, size(reply["file"])), (FILES / name / "pictures", (1280, 720)))
    ok("screenshot", name, out / "a.png")
    ok("screenshot", name, out / "half.png", "--small")
    ok("screenshot", name, out / "part.png", "--around", "640,360")
    ok("screenshot", name, out / "corner.png", "--around", "5,5")
    ok("arrange", name, "side-by-side")
    ok("screenshot", name, out / "window.png", "--window", "probe")
    check("sizes", [size(out / f"{f}.png") for f in ("a", "half", "part", "corner", "window")],
          [(1280, 720), (640, 360), (480, 270), (245, 140), (640, 720)])
    ok("screenshot", name, out / "all.png", "--all")
    ok("screenshot", name, out / "last.png", "--last", 2)
    check("sheets", [size(out / f"{f}.png")[0] > 1280 for f in ("all", "last")], [True, True])
    check("a folder that isn't there", run("screenshot", name, "/nowhere/a.png").returncode, 1)
    check("a name that isn't a picture's", run("screenshot", name, out / "a.txt").returncode, 2)
    ok("stop", name)
    check("pictures outlive the screen", Path(reply["file"]).exists())
    ok("clean")
    check("until clean", Path(reply["file"]).exists(), False)


FORMS = {
    "GTK 3": ["env", "GDK_BACKEND=wayland", "python3", HERE / "form3.py"],
    "GTK 3 on X11": ["env", "GDK_BACKEND=x11", "python3", HERE / "form3.py"],
    "GTK 4": ["python3", HERE / "form4.py"],
    "libadwaita": ["python3", HERE / "form4.py", "adw"],
    "Qt Quick": ["env", "QT_FORCE_STDERR_LOGGING=1", "QT_QPA_PLATFORM=wayland", "/usr/lib/qt6/bin/qml", HERE / "form.qml"],
    "Qt Quick on X11": ["env", "QT_FORCE_STDERR_LOGGING=1", "QT_QPA_PLATFORM=xcb", "/usr/lib/qt6/bin/qml", HERE / "form.qml"],
}


class Form:
    """A program on a screen of its own, used by the numbers of its items."""

    def __init__(self, *command, options=()):
        self.name = start()
        ok("open", self.name, *options, "--", *command)
        self.again()

    def again(self, *options):
        self.list = data("items", self.name, *options)["items"]
        self.listed = {}
        for item in self.list:
            self.listed.setdefault(item["name"], item)

    def hits(self):
        time.sleep(0.2)
        return [x.split("HIT ")[1] for x in log(self.name, 1).splitlines() if "HIT " in x]

    def use(self, label, *options):
        """Click an item by its number; what the program says was used."""
        before = len(self.hits())
        item = self.listed.get(label) if isinstance(label, str) else label
        if not item:
            return f"not listed: {sorted(self.listed)}"
        done = run("click", self.name, item["number"], *options)
        return done.said if done.returncode else self.hits()[before:]


def items():
    for toolkit, command in FORMS.items():
        form = Form(*command)
        use, listed = form.use, lambda label: form.listed.get(label, {})

        def said(what, got, want):
            check(f"{toolkit}: {what}", got, want)
        said("the states", [listed(n).get("states") for n in ("Never this", "Remember it")], [["disabled"], []])
        first = listed("Press main").get("number")
        said("a key that changes nothing says so", data("key", form.name, "shift")["changed"], None)
        said("a button", use("Press main"), ["main"])
        said("a search in --json", [i["name"] for i in data("items", form.name, "press", "main")["items"]], ["Press main"])
        said("a small icon", use("Tiny icon"), ["icon"])
        said("a checkbox", use("Remember it"), ["check"])
        said("a disabled button", "disabled" in use("Never this"), True)
        said("typing says where the screen changed", bool(data("type", form.name, "--into", listed("Name field")["number"], "abc")["changed"]), True)
        said("wait finds an item by its words", (data("wait", form.name, "abc", "--timeout", 5)["item"] or {}).get("name"), "Name field")
        said("a field", form.hits()[-1], "text abc")
        look = data("click", form.name, listed("Choices")["number"], "--look")["look"]
        said("--look lists what the click opened", (Path(look["file"]).exists(), "Second item" in [i["name"] for i in look["items"]["items"]]), (True, True))
        form.again()
        said("a menu", use("Second item"), ["menu"])
        use("Open dialog")
        time.sleep(0.5)
        blocked = use("Press main")
        said("what a dialog covers isn't used", blocked == [] or "covers" in blocked or "covered" in blocked or "isn't certain" in blocked, True)
        form.again()
        said("a button in a dialog", use("Confirm here"), ["dialog"])
        said("wait --gone returns once the dialog has closed", run("wait", form.name, "Confirm here", "--gone", "--timeout", 5).returncode, 0)
        time.sleep(0.5)
        form.again()
        said("a checkbox's state", listed("Remember it").get("states"), ["checked"])
        said("an item keeps its number in every list", listed("Press main").get("number"), first)
        said("a number no list had", "No list" in run("click", form.name, 999).said, True)
        said("a field's value", listed("Name field").get("value"), "abc")
        said("50 clicks on one item", len(use("Press main", "--times", 50)), 50)
        ok("stop", form.name)


def hard():
    for size, scale in (("", ()), (", 1.5 times the size", ("QT_SCALE_FACTOR=1.5",))):
        form = Form("env", "QT_FORCE_STDERR_LOGGING=1", *scale, "/usr/lib/qt6/bin/qml", HERE / "hard.qml")
        split = form.listed.get("Pane split", {})
        check(f"a splitter two pixels thin is an item{size}", split.get("role"), "splitter")
        ok("drag", form.name, split.get("number"), split.get("x"), split.get("y", 0) + 80)
        check(f"and drags from its number{size}", form.hits()[-1:], ["split dragged"])
        for label in ("Übernehmen", "Größe ändern", "Настройки", "設定"):
            check(f"another script{size}: {label}", form.use(label), [label])
        check(f"the same name three times{size}", [form.use(i) for i in form.list if i["name"] == "Delete"],
              [["delete work.txt"], ["delete old.txt"], ["delete temp.txt"]])
        check(f"rows scrolled away aren't listed{size}", sum(i["name"].startswith("Row ") for i in form.list) < 8)
        row = form.listed["Row 3"]
        ok("scroll", form.name, form.listed["Row 1"]["x"], form.listed["Row 1"]["y"], "down", 8)
        time.sleep(0.4)
        check(f"a row since scrolled away isn't clicked{size}", re.search("scrolled|gone", str(clicked := form.use(row))) and True or clicked)
        form.again()
        last = [i for i in form.list if i["name"].startswith("Row ")][-2 if not size else 1]
        check(f"a row scrolled into view{size}", form.use(last), [last["name"].lower()])
        for label, says, why in (("Leaves", "leaves", "gone"), ("Switches off", "off", "disabled"), ("Runs away", "runs", "")):
            form.again()
            check(f"clicks stop when it {label.lower()}{size}", form.use(label, "--times", 12), [f"{says} {n}" for n in (1, 2, 3)])
        ok("stop", form.name)

    form = Form("env", "QT_FORCE_STDERR_LOGGING=1", "/usr/lib/qt6/bin/qml", HERE / "two.qml")
    windows = {w["title"]: w["id"] for w in data("windows", form.name)}
    form.again("--window", windows["First"])
    refresh = form.listed["Refresh"]
    form.use("Ask")
    until(lambda: "First's dialog" in ok("windows", form.name))
    check("a button a dialog came over isn't clicked", "covers" in str(clicked := form.use(refresh)) or clicked)
    windows = {w["title"]: w["id"] for w in data("windows", form.name)}
    form.again("--window", windows["First"])
    check("a button under a dialog isn't listed", "Refresh" in form.listed, False)
    check("a search for it says it is covered", ok("items", form.name, "refresh", "--window", windows["First"]).split("\n")[-1],
          "One more item is covered or scrolled out of view.")
    form.again("--window", windows["First's dialog"])
    check("a button in the dialog", form.use("Format disk"), ["FORMAT"])
    # The second window's items, once it has drawn them: on a busy computer
    # its first frame can come after the dialog's.
    until(lambda: form.again("--window", windows["Second"]) or "Open second" in form.listed, 15)
    check("the second window's button is listed", "Open second" in form.listed, True)
    second = form.listed.get("Open second", {})
    ok("focus", form.name, windows["First"])
    check("a window behind comes to the front for its item", form.use(second), ["second"])
    form.again("--window", windows["First's dialog"])
    ok("close", form.name, windows["First's dialog"])
    time.sleep(0.5)
    check("an item of a closed window", "closed" in str(form.use("Format disk")), True)
    form.again("--window", windows["First"])
    check("the button once the dialog is gone", form.use("Refresh"), ["refresh"])
    ok("stop", form.name)

    for toolkit, command in {"GTK 3 on X11": ["env", "GDK_BACKEND=x11", "GDK_SCALE=2", "python3", HERE / "form3.py"],
                             "GTK 4 on X11": ["env", "GDK_BACKEND=x11", "GDK_SCALE=2", "python3", HERE / "form4.py"],
                             "GTK 3": ["env", "GDK_BACKEND=wayland", "GDK_DPI_SCALE=1.5", "python3", HERE / "form3.py"],
                             "Qt Quick on X11": ["env", "QT_FORCE_STDERR_LOGGING=1", "QT_QPA_PLATFORM=xcb", "QT_SCALE_FACTOR=1.5", "/usr/lib/qt6/bin/qml", HERE / "form.qml"]}.items():
        form = Form(*command)
        check(f"{toolkit}, larger: a button and an icon", [form.use("Press main"), form.use("Tiny icon")], [["main"], ["icon"]])
        form.use("Choices")
        form.again()
        check(f"{toolkit}, larger: a menu", form.use("Second item"), ["menu"])
        ok("stop", form.name)


class Watcher:
    """The bar's live view: takes each picture and asks for the next."""

    def __init__(self, name):
        self.process = subprocess.Popen(["karchy-agent-screen", "__watch", name], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.pictures, self.answering = [], True
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        for line in self.process.stdout:
            with open(line.decode().strip(), "rb") as file:
                self.pictures.append(file.read())
            if self.answering:
                self.answer()

    def answer(self):
        try:
            self.process.stdin.write(b"\n")
            self.process.stdin.flush()
        except OSError:
            pass

    def settled(self):
        """How many pictures there are once no more come."""
        seen = -1
        while seen != len(self.pictures):
            seen = len(self.pictures)
            time.sleep(1)
        return seen


def cut(bmp, x, y, width, height):
    """A part of a 32-bit picture whose rows go down."""
    start, across = int.from_bytes(bmp[10:14], "little"), int.from_bytes(bmp[18:22], "little")
    return b"".join(bmp[start + (row * across + x) * 4:][:width * 4] for row in range(y, y + height))


def watching():
    name = start()
    ok("open", name, "--", *PROBE)
    view = Watcher(name)
    before = view.settled()
    check("a watched screen is seen at once", before > 0 and len(view.pictures[-1]), 54 + 1280 * 720 * 4)
    left = data("list")[0]["secondsLeft"]
    time.sleep(3)
    check("a still screen sends nothing", len(view.pictures), before)
    check("watching doesn't put off the end", data("list")[0]["secondsLeft"] <= left - 2)
    ok("mouse", name, "move", 900, 600)
    check("the agent's pointer is in it", view.settled() > before and cut(view.pictures[-1], 895, 595, 30, 35) != cut(view.pictures[before - 1], 895, 595, 30, 35))
    view.answering = False
    seen = len(view.pictures)
    for x in range(100, 900, 100):
        ok("mouse", name, "move", x, 300)
    time.sleep(0.5)
    check("pictures wait for the window", len(view.pictures) - seen <= 1)
    view.answering = True
    view.answer()
    view.settled()
    check("then the newest comes, not a queue", len(view.pictures) - seen <= 4)
    view.process.kill()
    view.process.wait()
    check("a killed view leaves nothing", sorted(p.name for p in RUN.iterdir()), [name])
    check("and the screen goes on", run("windows", name).returncode, 0)

    view = Watcher(name)
    view.settled()
    view.process.stdin.close()
    check("a view whose window is gone ends", until(lambda: view.process.poll() is not None, 3))
    view = Watcher(name)
    view.settled()
    view.answering = False
    ok("mouse", name, "move", 500, 500)
    time.sleep(0.3)
    ok("stop", "--from-panel", name)
    check("a picture outlasts its screen until the window has it", view.process.poll(), None)
    view.answer()
    check("a view ends with its screen", until(lambda: view.process.poll() == 0, 5))
    check("and can say why", json.loads(ok("__why", name))["reason"], "panel")
    check("no view of a closed screen", run("__watch", name).returncode, 1)
    check("no view outside the screens", run("__watch", "../../etc").returncode, 1)


PARTS = {"screens": screens, "ends": ends, "x11": x11, "input": pointer, "pictures": pictures, "items": items, "hard": hard, "recording": recording, "watching": watching}
for part in sys.argv[1:] or PARTS:
    began = time.monotonic()
    PARTS[part]()
    print(f"{part}: {time.monotonic() - began:.0f} s", flush=True)
print(f"agent-screen: {passed} passed, {failed} failed")
sys.exit(1 if failed else 0)
