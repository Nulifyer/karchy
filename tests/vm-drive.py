#!/usr/bin/env python3
"""karchy vm type|key|click|drag|scroll|exec (karchy-vm-drive, D-365) against a
stand-in karchy-vm, QEMU monitor and guest agent: the keys each character and
combo presses, where a pixel lands on the tablet (one screen and two), clicks
counted, wrong input refused before anything is sent, and a command's output,
exit status, time limit, and an agent that isn't there or goes away.
Usage: tests/vm-drive.py [repo root]
"""

import base64
import json
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

root = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
tmp = Path(tempfile.mkdtemp())
passed = failed = 0


def check(name, got, want):
    global passed, failed
    if got == want:
        passed += 1
    else:
        failed += 1
        print(f"FAIL: {name}: got [{got}] want [{want}]")


(tmp / "bin").mkdir()
shutil.copy(root / "bin/karchy-vm-drive", tmp / "bin")
(tmp / "bin/karchy-i18n").symlink_to(root / "bin/karchy-i18n")
info = {"state": "running", "run": str(tmp), "screens": 1, "os": "linux"}
(tmp / "screen.png").write_bytes(b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR" + struct.pack(">II", 1280, 800))
(tmp / "bin/karchy-vm").write_text(f"""#!/bin/bash
case $1 in
  status) [[ $2 == box ]] || {{ echo "karchy-vm: no VM '$2'" >&2; exit 1; }}; cat {tmp}/info.json ;;
  screenshot) cp {tmp}/screen.png "$3" ;;
esac
""")
(tmp / "bin/karchy-vm").chmod(0o755)
sent = []       # what the monitor was told
asked = []      # what the agent was asked
agent = {"screen2": "connected", "gone": False}


def serve(path, talk):
    server = socket.socket(socket.AF_UNIX)
    server.bind(str(tmp / path))
    server.listen()

    def loop():
        while True:
            client, _ = server.accept()
            with client, client.makefile("rw") as stream:
                try:
                    talk(stream)
                except (OSError, ValueError):
                    pass
    threading.Thread(target=loop, daemon=True).start()


def say(stream, reply):
    stream.write(json.dumps(reply) + "\n")
    stream.flush()


def monitor(stream):
    say(stream, {"QMP": {}})
    for line in stream:
        command = json.loads(line)
        if command["execute"] == "qmp_capabilities":
            say(stream, {"return": {}})
        elif "nokey" in line:
            say(stream, {"error": {"desc": "Parameter 'data' does not accept value 'nokey'"}})
        else:
            sent.append(command)
            say(stream, {"event": "RTC_CHANGE"})
            say(stream, {"return": {}})


def guest(stream):
    for line in stream:
        command = json.loads(line)
        arguments = command["arguments"]
        if command["execute"] == "guest-sync":
            say(stream, {"return": 12})  # an earlier client's, left unread
            say(stream, {"return": arguments["id"]})
        elif command["execute"] == "guest-exec":
            asked.append([arguments["path"], *arguments["arg"]])
            say(stream, {"return": {"pid": 5}})
        elif agent["gone"]:
            return
        else:
            screen = "Virtual-2" in asked[-1][-1]
            say(stream, {"return": {"exited": True, "exitcode": 0 if screen else 7, "err-data": base64.b64encode(b"oops\n").decode(),
                                    "out-data": base64.b64encode((agent["screen2"] if screen else "out").encode()).decode()}})


serve("qmp.sock", monitor)
env = {**os.environ, "KARCHY_PATH": str(root), "HOME": str(tmp), "LC_ALL": "C"}
env.pop("KARCHY_LANGUAGE", None)


def drive(*args, stdin="", **change):
    (tmp / "info.json").write_text(json.dumps({**info, **change}))
    sent.clear()
    asked.clear()
    done = subprocess.run([str(tmp / "bin/karchy-vm-drive"), *map(str, args)], capture_output=True, text=True, input=stdin, env=env)
    return done.returncode, done.stdout, done.stderr.strip()


def keys():
    return " ".join("-".join(k["data"] for k in c["arguments"]["keys"]) for c in sent)


def pointer():
    """Each event as x,y (a screen pixel) or the button and whether it went down."""
    out = []
    for command in sent:
        events = [e["data"] for e in command["arguments"]["events"]]
        if "axis" in events[0]:
            out.append((events[0]["value"], events[1]["value"]))
        else:
            out.append(("+" if events[0]["down"] else "-") + events[0]["button"])
    return out


def pixel(position, width=1280, height=800):
    """The pixel QEMU's tablet position is in."""
    return position[0] * width // 32767, position[1] * height // 32767


# ---- keys
drive("type", "box", "aB", "1!")
check("type: words and shifted characters", keys(), "a shift-b spc 1 shift-1")
drive("type", "box", "--enter", "--", "--x")
check("type: text that looks like an option", keys(), "minus minus x ret")
drive("type", "box", "a\tb\n")
check("type: tab and line end", keys(), "a tab b ret")
check("type: a character the keyboard lacks", drive("type", "box", "aé"),
      (1, "", "karchy-vm: can't type 'é': the characters of a US keyboard can be typed"))
check("type: nothing sent then", sent, [])
drive("key", "box", "ctrl+shift+T", "super", "Alt+F4", "meta_l-ret", "ctrl++", "ctrl+-", "?", "PageUp")
check("key: combos", keys(), "ctrl-shift-t meta_l alt-f4 meta_l-ret ctrl-shift-equal ctrl-minus shift-slash pgup")
check("key: an unknown one", drive("key", "box", "nokey")[::2], (1, "karchy-vm: 'nokey' is not a key: join key names with +, such as ctrl+shift+t"))
check("key: a broken combo", drive("key", "box", "ctrl+")[0], 2)

# ---- pointer
for x, y in ((0, 0), (640, 400), (1279, 799)):
    drive("click", "box", x, y)
    events = pointer()
    check(f"click {x},{y}: lands on the pixel", pixel(events[1]), (x, y))
    check(f"click {x},{y}: arrives, presses, releases", events[2:], ["+left", "-left"])
drive("click", "box", 5, 5, "--right", "--times", 3)
check("click: right, three times", pointer()[2:], ["+right", "-right"] * 3)
drive("click", "box", 5, 5, "--double")
check("click: double", pointer()[2:], ["+left", "-left"] * 2)
drive("drag", "box", 10, 20, 110, 220)
events = pointer()
check("drag: from, held, to", (pixel(events[1]), events[2], pixel(events[-2]), events[-1]), ((10, 20), "+left", (110, 220), "-left"))
drive("scroll", "box", 5, 5, "down", 2)
check("scroll: two steps", pointer()[2:], ["+wheel-down", "-wheel-down"] * 2)
for args in ((5,), (5, "x"), (5, 5, "--times", 0), (5, 5, "--times", 1001), (5, 5, "--screen", 3), (5, 5, "--nope"), (-1, 5)):
    check(f"click {args}: usage", (drive("click", "box", *args)[0], sent), (2, []))
check("click: outside the screen", drive("click", "box", 1280, 5), (1, "", "karchy-vm: 1280,5 is outside the screen (1280x800)"))
check("click: no second screen", drive("click", "box", 5, 5, "--screen", 2)[2], "karchy-vm: the second screen of 'box' is not turned on")

# ---- commands
check("exec: no agent", drive("exec", "box", "true"), (125, "", "karchy-vm: the guest agent did not answer; the guest needs qemu-guest-agent running"))
drive("click", "box", 640, 400, screens=2)
check("two screens, no agent: one counts", pixel(pointer()[1]), (640, 400))
serve("qga.sock", guest)
drive("click", "box", 640, 400, "--screen", 2, screens=2)
check("the second screen, to the right", pixel(pointer()[1], 2560), (1920, 400))
drive("click", "box", 640, 400, screens=2)
check("the first of two", pixel(pointer()[1], 2560), (640, 400))
agent["screen2"] = "disconnected"
check("the second one off", drive("click", "box", 5, 5, "--screen", 2, screens=2)[0], 1)
check("exec: output, errors and status", drive("exec", "box", "echo", "hi"), (7, "out", "oops"))
check("exec: as given", asked, [["/bin/bash", "-c", "echo hi"]])
drive("exec", "box", "--timeout", 9, "--", "--x")
check("exec: a time limit", asked, [["/usr/bin/timeout", "-k", "5", "9", "/bin/bash", "-c", "--x"]])
drive("exec", "box", "-", stdin="a\nb")
check("exec: from standard input", asked[0][-1], "a\nb")
drive("exec", "box", "--user", "echo 'x'")
check("exec: as who is signed in", asked[0][-1].endswith("""bash -c 'echo '"'"'x'"'"''"""), True)
check("exec: Windows", drive("exec", "box", "dir", os="windows")[::2], (125, "karchy-vm: exec runs commands in Linux guests only"))
agent["gone"] = True
check("exec: the guest goes away", drive("exec", "box", "reboot")[0], 125)
check("a VM that is off", drive("click", "box", 5, 5, state="stopped")[::2], (1, "karchy-vm: 'box' is not running (karchy vm start box)"))
check("no such VM", drive("key", "other", "a")[::2], (1, "karchy-vm: no VM 'other'"))

# ---- printed, for tools/vm on Proxmox
code, out, _ = drive("--print", "1280x800", "key", "enter")
check("printed", [json.loads(line) for line in out.splitlines()],
      [{"execute": "send-key", "arguments": {"keys": [{"type": "qcode", "data": "ret"}], "hold-time": 100}}, {"pause": 0.2}])

shutil.rmtree(tmp)
print(f"vm-drive: {passed} passed, {failed} failed")
sys.exit(failed > 0)
