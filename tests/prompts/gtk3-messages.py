#!/usr/bin/env python3
"""Real GtkMessageDialogs with the karchy-message-dialog module (D-245)
against a stand-in prompt service on $XDG_RUNTIME_DIR/karchy-prompt.sock,
drawn by broadway: one shaped like Electron's (VS Code's close prompt, with
its "Don't ask again" box) through gtk_dialog_run, an async show, Escape,
stock buttons, markup, a destructive button, a dialog shown again, the app
destroying the dialog during the question, and GTK's own dialog
when the dialog holds something the shell can't draw, when nothing listens
and when the service goes away. Run by tests/prompts-gtk3.sh; GTK3_MODULES
names the module.
"""
import json
import os
import socket
import threading
import time

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import GLib, Gtk  # noqa: E402

PATH = os.path.join(os.environ["XDG_RUNTIME_DIR"], "karchy-prompt.sock")

failures = 0


def check(name, ok, detail=""):
    global failures
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else ": " + str(detail)))
    if not ok:
        failures += 1


class Service:
    """The shell's prompt service, as far as the module sees it: one JSON
    line in, one JSON line out. `answer` is what the next question gets: a
    dict to send, bytes to send as they are and close, ("late", seconds,
    dict) to send after a wait, "hang" to answer nothing, "drop" to close at
    once."""

    def __init__(self):
        self.requests = []
        self.closed = []
        self.answer = {}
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
        line = f.readline()
        if not line:
            conn.close()
            return
        self.requests.append(json.loads(line))
        answer = self.answer
        if answer == "drop":
            conn.close()
            return
        if isinstance(answer, bytes):
            try:
                conn.sendall(answer)
            except OSError:
                pass
            conn.close()
            return
        if isinstance(answer, tuple):
            time.sleep(answer[1])
            try:
                conn.sendall((json.dumps(answer[2]) + "\n").encode())
            except OSError:
                pass
        elif answer != "hang":
            time.sleep(0.15)
            conn.sendall((json.dumps(answer) + "\n").encode())
        # Waits for the module to close its end.
        rest = f.readline()
        self.closed.append(rest == b"")
        conn.close()

    def stop(self):
        self.sock.close()
        os.unlink(PATH)


def pump(seconds):
    end = time.time() + seconds
    while time.time() < end:
        Gtk.main_iteration_do(False)
        time.sleep(0.01)


def message(text="Do you want to save the changes you made to notes.md?", buttons=Gtk.ButtonsType.NONE,
            kind=Gtk.MessageType.WARNING):
    d = Gtk.MessageDialog(modal=True, message_type=kind, buttons=buttons, text=text)
    d.mapped = False
    d.connect("map", lambda w: setattr(w, "mapped", True))
    return d


service = Service()

# VS Code's close prompt as Electron builds it: three buttons with
# mnemonics, the default one, the detail, the title and a check box in the
# message area; asked through gtk_dialog_run.
d = message()
d.format_secondary_text("Your changes will be lost if you don't save them.")
d.set_title("Visual Studio Code")
check_button = Gtk.CheckButton(label="Don't ask again")
d.get_message_area().add(check_button)
check_button.show()
d.add_button("_Save", 0)
d.add_button("Do_n't Save", 1)
d.add_button("_Cancel", 2)
d.set_default_response(0)
service.answer = {"button": "1", "checks": {"0": True}}
grabbed = []


def sample_grab():
    if not service.requests:
        return True
    grabbed.append(Gtk.grab_get_current() is not None)
    return False


GLib.timeout_add(10, sample_grab)
r = d.run()
req = service.requests[-1] if service.requests else {}
check("electron: run returns the chosen button's id", r == 1, r)
check("electron: the check box as it was left", check_button.get_active())
check("electron: GTK's dialog never appeared", not d.mapped)
check("electron: the app's input waited (modal)", grabbed == [True], grabbed)
check("electron: no grab left", Gtk.grab_get_current() is None)
check("electron: kind, title, type, text and detail",
      req.get("kind") == "message" and req.get("title") == "Visual Studio Code" and req.get("type") == "warning"
      and req.get("text") == "Do you want to save the changes you made to notes.md?"
      and req.get("detail") == "Your changes will be lost if you don't save them.", req)
check("electron: the buttons in order, words without underscores, their keys",
      [(b["label"], b["mnemonic"]) for b in req.get("buttons", [])]
      == [("Save", "s"), ("Don't Save", "n"), ("Cancel", "c")], req.get("buttons"))
check("electron: the default button", [b["default"] for b in req.get("buttons", [])] == [True, False, False],
      req.get("buttons"))
check("electron: the check box", req.get("checks") == [{"id": "0", "label": "Don't ask again", "checked": False,
                                                        "sensitive": True}], req.get("checks"))
pump(0.3)
check("electron: the connection closed after the answer", service.closed[-1:] == [True], service.closed)
d.destroy()

# Shown without run: the "response" handler gets it. Escape in the shell
# answers as Escape in GTK's dialog does.
d = message("Close the window?")
d.add_button("_Close", Gtk.ResponseType.OK)
got = []
d.connect("response", lambda w, r: got.append(r))
service.answer = {"cancel": True}
d.show()
pump(1.0)
check("async: Escape is GTK's delete-event response", got == [Gtk.ResponseType.DELETE_EVENT], got)
check("async: never appeared", not d.mapped)

# The same dialog shown again asks again.
got.clear()
service.answer = {"button": "0"}
before = len(service.requests)
d.show()
pump(1.0)
check("again: a second question", len(service.requests) == before + 1, len(service.requests))
check("again: its answer", got == [Gtk.ResponseType.OK], got)
d.destroy()

# GTK's stock buttons, a destructive one, and markup.
d = message(buttons=Gtk.ButtonsType.YES_NO, kind=Gtk.MessageType.QUESTION)
d.set_markup("Delete <b>budget.ods</b>?")
d.get_widget_for_response(Gtk.ResponseType.YES).get_style_context().add_class("destructive-action")
service.answer = {"button": "1"}
r = d.run()
req = service.requests[-1]
labels = [b["label"] for b in req["buttons"]]
check("stock: the words GTK shows", labels == ["No", "Yes"], labels)
check("stock: the answer", r == Gtk.ResponseType.YES, r)
check("markup: taken out", req["text"] == "Delete budget.ods?", req["text"])
check("destructive: marked", [b["destructive"] for b in req["buttons"]] == [False, True], req["buttons"])
check("question: its type", req["type"] == "question", req["type"])
d.destroy()

# The app takes its question back (Electron destroys the dialog): the
# connection closes, which closes the shell's card.
d = message("Still there?")
d.add_button("_OK", Gtk.ResponseType.OK)
service.answer = "hang"
closed = len(service.closed)
d.show()
pump(0.5)
d.destroy()
pump(0.5)
check("destroy: the shell's question ends", service.closed[closed:] == [True], service.closed[closed:])

# Answers the real shell never sends: none of them picks a button; each is
# the dialog dismissed, as Escape is.
def dismissed(name, answer, seconds=1.0):
    d = message("Discard the changes?")
    d.add_button("_Discard", Gtk.ResponseType.REJECT)
    d.add_button("_Cancel", Gtk.ResponseType.CANCEL)
    got = []
    d.connect("response", lambda w, r: got.append(r))
    service.answer = answer
    d.show()
    pump(seconds)
    check("bad answer: " + name, got == [Gtk.ResponseType.DELETE_EVENT] and not d.mapped, (got, d.mapped))
    d.destroy()


dismissed("a word for the button", {"button": "abc"})
dismissed("digits and more", {"button": "0x"})
dismissed("a sign", {"button": "-1"})
dismissed("a space", {"button": " 0"})
dismissed("a button past the last", {"button": "2"})
dismissed("a huge number", {"button": "4294967296"})
dismissed("a number, not a string", {"button": 0})
dismissed("checks that aren't an object", {"checks": "yes", "button": "x"})
dismissed("truncated JSON", b'{"button": "0"')
dismissed("truncated JSON on a line", b'{"button": "0", "che\n')
dismissed("not an object", b'["0"]\n')
dismissed("a 1 MB line of junk", b"x" * (1 << 20) + b"\n", 2.0)

# A 1 MB answer that is well formed is still its answer.
d = message("Keep it?")
d.add_button("_Keep", Gtk.ResponseType.OK)
got = []
d.connect("response", lambda w, r: got.append(r))
service.answer = {"button": "0", "checks": {"0": "true"}, "padding": "x" * (1 << 20)}
d.show()
pump(2.0)
check("1 MB answer: its button", got == [Gtk.ResponseType.OK], got)
d.destroy()

# A shell slow to answer is waited for: the person may still be reading.
d = message("Slow?")
d.add_button("_OK", Gtk.ResponseType.OK)
got = []
d.connect("response", lambda w, r: got.append(r))
service.answer = ("late", 1.5, {"button": "0"})
d.show()
pump(2.5)
check("late: the answer when it comes", got == [Gtk.ResponseType.OK] and not d.mapped, (got, d.mapped))
d.destroy()

# An answer after the app took the question back goes nowhere.
d = message("Gone?")
d.add_button("_OK", Gtk.ResponseType.OK)
got = []
d.connect("response", lambda w, r: got.append(r))
service.answer = ("late", 0.5, {"button": "0"})
d.show()
pump(0.2)
d.destroy()
pump(1.0)
check("late after destroy: no response", got == [], got)

# Something the shell doesn't draw (an entry): GTK's own dialog, no question.
d = message("Rename to:")
entry = Gtk.Entry()
d.get_message_area().add(entry)
entry.show()
d.add_button("_Rename", Gtk.ResponseType.OK)
before = len(service.requests)
d.show()
pump(0.5)
check("entry: GTK's dialog", d.mapped)
check("entry: the shell isn't asked", len(service.requests) == before)
d.destroy()

# The service closes without an answer (the shell went away): GTK's dialog.
d = message("Quit?")
d.add_button("_Quit", Gtk.ResponseType.OK)
service.answer = "drop"
d.show()
pump(1.0)
check("gone: GTK's dialog", d.mapped)
d.destroy()

# Nothing listens: GTK's dialog.
service.stop()
d = message("Quit?")
d.add_button("_Quit", Gtk.ResponseType.OK)
d.show()
pump(0.5)
check("absent: GTK's dialog", d.mapped)
d.destroy()

print("ALL PASS" if failures == 0 else "%d FAILED" % failures)
