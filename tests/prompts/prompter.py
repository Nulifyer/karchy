#!/usr/bin/env python3
"""karchy-prompter (D-246) on a private session bus, between gcr's own
client (Gcr.SystemPrompt, what gcr-ssh-agent and pinentry-gnome3 use) and a
stand-in for the shell's prompt service: the password and the choice come
back through gcr's secret exchange, a cancel is a cancel, a second
password on the same prompt is asked on the same connection and marked
wrong when the caller warns, a confirmation is a message, closing the
prompt closes the shell's card, and with no shell a prompt is cancelled.
With oo7-daemon installed, also the keyring's own prompt: a new keyring
created through the Secret Service asks for its password here.
Run by tests/prompts-prompter.sh inside dbus-run-session.
"""
import json
import os
import socket
import subprocess
import sys
import threading
import time

import gi

gi.require_version("Gcr", "4")
from gi.repository import Gcr, Gio, GLib  # noqa: E402

REPO = sys.argv[1]
PATH = os.path.join(os.environ["XDG_RUNTIME_DIR"], "karchy-prompt.sock")
failures = 0


def check(name, ok, detail=""):
    global failures
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else ": " + str(detail)), flush=True)
    if not ok:
        failures += 1


class Shell:
    """The prompt service as the prompter sees it. `answers` is what each
    next request gets, in order."""

    def __init__(self):
        self.requests = []
        self.closed = 0
        self.answers = []
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.bind(PATH)
        self.sock.listen(8)
        threading.Thread(target=self.serve, daemon=True).start()

    def serve(self):
        while True:
            try:
                conn, _ = self.sock.accept()
            except OSError:
                return
            threading.Thread(target=self.one, args=(conn,), daemon=True).start()

    def one(self, conn):
        f = conn.makefile("rb")
        while True:
            line = f.readline()
            if not line:
                self.closed += 1
                conn.close()
                return
            self.requests.append(json.loads(line))
            answer = self.answers.pop(0) if self.answers else {"cancel": True}
            conn.sendall((json.dumps(answer) + "\n").encode())

    def stop(self):
        self.sock.close()
        os.unlink(PATH)


def wait_for(cond, seconds=5):
    end = time.time() + seconds
    while time.time() < end:
        if cond():
            return True
        time.sleep(0.05)
    return False


shell = Shell()
prompter = subprocess.Popen([sys.executable, os.path.join(REPO, "bin/karchy-prompter")])
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
wait_for(lambda: bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                               "NameHasOwner", GLib.Variant("(s)", ("org.gnome.keyring.SystemPrompter",)),
                               None, 0, -1, None).unpack()[0])

# A password, with the choice ticked: both come back.
shell.answers = [{"password": "hunter2", "choice": True}]
p = Gcr.SystemPrompt.open(5, None)
p.set_title("Unlock Keyring")
p.set_message("Authentication required")
p.set_description("An application wants access to the keyring “Login”")
p.set_choice_label("Unlock whenever I sign in")
p.set_continue_label("_Unlock")
secret = p.password(None)
req = shell.requests[-1]
check("password: the secret through the exchange", secret == "hunter2", secret)
check("password: the choice", p.get_choice_chosen() is True)
check("password: the request", req.get("kind") == "password" and req.get("title") == "Unlock Keyring"
      and req.get("text") == "Authentication required" and req.get("accept") == "Unlock"
      and req.get("choice") == {"label": "Unlock whenever I sign in", "checked": False}
      and req.get("wrong") is False, req)

# The caller warns and asks again: the same connection, marked wrong.
shell.answers = [{"password": "right"}]
p.set_warning("The unlock password was incorrect")
secret = p.password(None)
check("again: asked on the same connection", shell.closed == 0, shell.closed)
check("again: marked wrong", shell.requests[-1].get("wrong") is True, shell.requests[-1])
check("again: the new secret", secret == "right", secret)

# Done: the card closes.
p.close(None)
check("close: the shell's card closes", wait_for(lambda: shell.closed == 1), shell.closed)

# Cancel.
shell.answers = [{"cancel": True}]
p = Gcr.SystemPrompt.open(5, None)
p.set_message("Enter the passphrase for id_ed25519")
check("cancel: no password", p.password(None) is None)
p.close(None)

# A new password, typed twice in the card.
shell.answers = [{"password": "new"}]
p = Gcr.SystemPrompt.open(5, None)
p.set_password_new(True)
p.password(None)
check("new: asked twice", shell.requests[-1].get("confirm") is True, shell.requests[-1])
p.close(None)

# A confirmation is a message with the caller's buttons.
shell.answers = [{"button": "yes", "checks": {}}]
p = Gcr.SystemPrompt.open(5, None)
p.set_message("Allow the key to be used?")
p.set_continue_label("_Allow")
reply = p.confirm(None)
req = shell.requests[-1]
check("confirm: continue", reply == Gcr.PromptReply.CONTINUE, reply)
check("confirm: a message", req.get("kind") == "message" and req.get("keep") is True
      and [b["label"] for b in req["buttons"]] == ["Cancel", "Allow"], req)
p.close(None)

# The keyring itself: oo7-daemon asks for a new keyring's password here.
oo7 = "/usr/lib/oo7-daemon"
if os.path.exists(oo7):
    home = os.environ["KARCHY_TEST_HOME"]
    shell.answers = [{"password": "keyring-pw"}, {"password": "keyring-pw"}]
    before = len(shell.requests)
    daemon = subprocess.Popen([oo7], env=dict(os.environ, HOME=home, XDG_DATA_HOME=home + "/data"),
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    ok = wait_for(lambda: bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                                        "NameHasOwner", GLib.Variant("(s)", ("org.freedesktop.secrets",)),
                                        None, 0, -1, None).unpack()[0])
    if ok:
        props = {"org.freedesktop.Secret.Collection.Label": GLib.Variant("s", "Work")}
        _, prompt = bus.call_sync("org.freedesktop.secrets", "/org/freedesktop/secrets",
                                  "org.freedesktop.Secret.Service", "CreateCollection",
                                  GLib.Variant("(a{sv}s)", (props, "")), None, 0, -1, None).unpack()
        completed = []
        bus.signal_subscribe(None, "org.freedesktop.Secret.Prompt", "Completed", prompt, None, 0,
                             lambda *a: completed.append(a[5].unpack()))
        if prompt != "/":
            bus.call_sync("org.freedesktop.secrets", prompt, "org.freedesktop.Secret.Prompt", "Prompt",
                          GLib.Variant("(s)", ("",)), None, 0, -1, None)
        ctx = GLib.MainContext.default()
        end = time.time() + 8
        while time.time() < end and not completed:
            ctx.iteration(False)
            time.sleep(0.02)
        asked = shell.requests[before:]
        check("oo7: its prompt reaches the shell", any(r.get("kind") == "password" for r in asked), asked)
        check("oo7: the keyring is made", bool(completed) and completed[0][0] is False, completed)
    else:
        check("oo7: the daemon started", False)
    daemon.terminate()
    daemon.wait()

# No shell: the prompt is cancelled, and nothing hangs.
shell.stop()
p = Gcr.SystemPrompt.open(5, None)
check("no shell: cancelled", p.password(None) is None)
p.close(None)

prompter.terminate()
prompter.wait()
print("ALL PASS" if failures == 0 else "%d FAILED" % failures)
