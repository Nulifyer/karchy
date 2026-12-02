#!/usr/bin/env python3
"""karchy-pinentry (D-246) against a stand-in for the shell's prompt
service: the Assuan conversation gpg-agent has with a pinentry (GETPIN, a
wrong passphrase asked again on the same connection, a new passphrase
typed twice, cancel, CONFIRM with three buttons, MESSAGE), percent escapes
both ways, and the usual pinentry when the shell isn't there. With gpg
installed, also gpg itself: a key protected by a passphrase signs once
karchy-pinentry, as gpg-agent's pinentry, gets the passphrase from the card.
Run by tests/prompts-pinentry.sh.
"""
import json
import os
import socket
import subprocess
import sys
import tempfile
import threading

REPO = sys.argv[1]
PINENTRY = os.path.join(REPO, "bin/karchy-pinentry")
PATH = os.path.join(os.environ["XDG_RUNTIME_DIR"], "karchy-prompt.sock")
failures = 0


def check(name, ok, detail=""):
    global failures
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else ": " + str(detail)), flush=True)
    if not ok:
        failures += 1


class Shell:
    def __init__(self):
        self.requests, self.answers, self.connections = [], [], 0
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
            self.connections += 1
            threading.Thread(target=self.one, args=(conn,), daemon=True).start()

    def one(self, conn):
        f = conn.makefile("rb")
        for line in f:
            self.requests.append(json.loads(line))
            answer = self.answers.pop(0) if self.answers else {"cancel": True}
            conn.sendall((json.dumps(answer) + "\n").encode())
        conn.close()

    def stop(self):
        self.sock.close()
        os.unlink(PATH)


def talk(commands, env=None):
    """The pinentry's replies to these commands, line by line."""
    p = subprocess.run([sys.executable, PINENTRY], input="".join(c + "\n" for c in commands),
                       capture_output=True, text=True, timeout=20, env=env)
    return p.stdout.splitlines()


shell = Shell()

# A passphrase, with gpg's escaped description; then refused and asked again.
shell.answers = [{"password": "first%pw"}, {"password": "second"}]
out = talk(["OPTION ttyname=/dev/pts/1", "SETKEYINFO n/ABC", "SETTITLE ",
            "SETDESC Please enter the passphrase to unlock the OpenPGP secret key:%0A%22Ann <ann@example.org>%22%0A255-bit EDDSA key",
            "SETPROMPT Passphrase:", "SETOK _OK", "SETCANCEL _Cancel", "GETPIN",
            "SETERROR Bad Passphrase (try 2 of 3)", "GETPIN", "BYE"])
check("greeting", out[0].startswith("OK Pleased to meet you"), out[:1])
check("getpin: the passphrase, escaped", "D first%25pw" in out, out)
check("getpin: asked again", "D second" in out, out)
first, second = shell.requests[0], shell.requests[1]
check("getpin: the request", first.get("kind") == "password"
      and first.get("text") == "Please enter the passphrase to unlock the OpenPGP secret key:"
      and first.get("detail") == "\"Ann <ann@example.org>\"\n255-bit EDDSA key"
      and first.get("prompt") == "Passphrase" and first.get("accept") == "OK" and first.get("cancel") == "Cancel"
      and first.get("wrong") is False, first)
check("again: marked wrong, karchy's words", second.get("wrong") is True and second.get("warning") == "", second)
check("again: one connection for the session", shell.connections == 1, shell.connections)

# A new passphrase, typed twice in the card.
shell.answers = [{"password": "new"}]
out = talk(["SETDESC Please enter the new passphrase", "SETREPEAT Repeat:", "GETPIN", "BYE"])
check("repeat: asked twice", shell.requests[-1].get("confirm") is True, shell.requests[-1])
check("repeat: said so", "S PIN_REPEATED" in out and "D new" in out, out)

# Cancel.
shell.answers = [{"cancel": True}]
out = talk(["GETPIN", "BYE"])
check("cancel", "ERR 83886179 Operation cancelled <Pinentry>" in out, out)

# CONFIRM with three buttons, each answer.
for button, want in (("ok", "OK"), ("notok", "ERR 83886194 Not confirmed <Pinentry>"),
                     ("cancel", "ERR 83886179 Operation cancelled <Pinentry>")):
    shell.answers = [{"button": button, "checks": {}}]
    out = talk(["SETDESC Do you trust this key?", "SETOK _Yes", "SETNOTOK _No", "CONFIRM", "BYE"])
    check("confirm " + button, out[-2] == want, out)
req = shell.requests[-1]
check("confirm: the buttons", [b["label"] for b in req["buttons"]] == ["Cancel", "No", "Yes"] and req.get("keep") is True, req)
shell.answers = [{"button": "ok", "checks": {}}]
talk(["SETDESC Done.", "MESSAGE", "BYE"])
check("message: one button", [b["id"] for b in shell.requests[-1]["buttons"]] == ["ok"], shell.requests[-1])

# gpg itself, through gpg-agent.
if subprocess.run(["which", "gpg"], capture_output=True).returncode == 0:
    home = tempfile.mkdtemp()
    env = dict(os.environ, GNUPGHOME=home)
    with open(os.path.join(home, "gpg-agent.conf"), "w") as f:
        f.write("pinentry-program %s\n" % PINENTRY)
    subprocess.run(["gpg", "--batch", "--pinentry-mode", "loopback", "--passphrase", "pw-123",
                    "--quick-gen-key", "Test <test@example.org>", "ed25519", "sign", "never"],
                   env=env, capture_output=True, timeout=60)
    before = len(shell.requests)
    shell.answers = [{"password": "pw-123"}]
    p = subprocess.run(["gpg", "--batch", "--yes", "--clearsign", "--output", "-"], input="hello\n",
                       env=env, capture_output=True, text=True, timeout=60)
    check("gpg: signs with the passphrase from the card", "BEGIN PGP SIGNATURE" in p.stdout, p.stderr[-300:])
    check("gpg: asked in the card", any(r.get("kind") == "password" for r in shell.requests[before:]),
          shell.requests[before:])
    subprocess.run(["gpgconf", "--kill", "gpg-agent"], env=env)
    subprocess.run(["rm", "-rf", home])

# No shell: the usual pinentry, told not to come back here.
shell.stop()
env = dict(os.environ)
env.pop("WAYLAND_DISPLAY", None)
env.pop("DISPLAY", None)
out = talk(["GETINFO flavor", "BYE"], env=env)
check("no shell: the usual pinentry", not any(line == "D karchy" for line in out), out)

print("ALL PASS" if failures == 0 else "%d FAILED" % failures)
