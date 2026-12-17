#!/usr/bin/env python3
"""Real GtkFileChooserDialogs with the karchy-file-chooser module (D-209)
against gtk3-picker-stub.py on a private session bus, drawn by broadway:
gtk_dialog_run and an async show, open, save (with and without the app's
own overwrite question), a folder, several files, cancel, filters, choices
and an extra widget's check button and combo, an app's own accept button,
the dialog shown again, a dialog destroyed during the pick, and GTK's own
dialog when Files isn't there or goes away. Run by tests/files-native.sh;
GTK3_MODULES names the module.

    gtk3-dialogs.py <stub script> <log>
"""
import json
import os
import subprocess
import sys
import time

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import GLib, Gtk  # noqa: E402

STUB, LOG = sys.argv[1], sys.argv[2]
DIR = "/tmp/karchy-gtk3"
os.makedirs(DIR + "/sub", exist_ok=True)
for name in ("a.txt", "b.txt"):
    open(os.path.join(DIR, name), "w").close()

failures = 0
stub = None


def check(name, ok, detail=""):
    global failures
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else ": " + str(detail)))
    if not ok:
        failures += 1


def entries():
    try:
        with open(LOG) as f:
            return [json.loads(line) for line in f if line.strip()]
    except FileNotFoundError:
        return []


def last_request():
    reqs = [e["request"] for e in entries() if "request" in e]
    return reqs[-1] if reqs else {}


def start_stub():
    global stub
    before = len(entries())
    stub = subprocess.Popen([sys.executable, STUB, LOG])
    deadline = time.time() + 10
    while time.time() < deadline and not any("ready" in e for e in entries()[before:]):
        time.sleep(0.05)


def stop_stub():
    global stub
    if stub:
        stub.terminate()
        stub.wait()
        stub = None
    time.sleep(0.2)


def pump(seconds):
    end = time.time() + seconds
    while time.time() < end:
        Gtk.main_iteration_do(False)
        time.sleep(0.01)


def pump_until(done, limit=60):
    """Runs the main loop until done() holds. What is waited for arrives when
    the module, the bus and the stub have each had their turn, and on a busy
    machine (a CI runner, under ASan) that takes longer than any fixed wait."""
    end = time.time() + limit
    while time.time() < end:
        while Gtk.events_pending():
            Gtk.main_iteration_do(False)
        if done():
            return True
        time.sleep(0.01)
    return done()


def dialog(title, action=Gtk.FileChooserAction.OPEN, accept=("_Open", Gtk.ResponseType.ACCEPT)):
    d = Gtk.FileChooserDialog(title=title, action=action)
    d.add_button("_Cancel", Gtk.ResponseType.CANCEL)
    d.add_button(accept[0], accept[1])
    d.mapped = False
    d.connect("map", lambda w: setattr(w, "mapped", True))
    return d


start_stub()

# Open, through gtk_dialog_run: the app's accept id, the file, never mapped,
# and the app's input held meanwhile (modal, as GTK's native dialog).
d = dialog("open")
d.set_current_folder(DIR)
grabbed = []
asked_before = len([e for e in entries() if "request" in e])


def sample_grab():
    # Once Files has the request (the stand-in answers 150 ms later): the
    # app's input is held then, not at some fixed moment that a busy
    # machine may not have reached yet.
    if len([e for e in entries() if "request" in e]) == asked_before:
        return True
    grabbed.append(Gtk.grab_get_current() is not None)
    return False


GLib.timeout_add(10, sample_grab)
r = d.run()
check("open: run returns the accept response", r == Gtk.ResponseType.ACCEPT, r)
check("open: the chosen file", d.get_filename() == DIR + "/a.txt", d.get_filename())
check("open: GTK's dialog never appeared", not d.mapped)
check("open: the app's input waited (modal)", grabbed == [True], grabbed)
check("open: no grab left", Gtk.grab_get_current() is None)
req = last_request()
check("open: the request", req.get("kind") == "open" and req.get("currentFolder") == DIR
      and req.get("acceptLabel") == "_Open" and req.get("multiple") is False, req)
check("open: the folder the file is in", d.get_current_folder() == DIR, d.get_current_folder())
d.destroy()

# Open, shown without run: the "response" handler gets it.
d = dialog("async")
got = []
d.connect("response", lambda w, r: got.append((r, w.get_filename())))
d.show()
pump_until(lambda: got)
check("async: the response handler", got == [(Gtk.ResponseType.ACCEPT, DIR + "/a.txt")], got)
check("async: never appeared", not d.mapped)
d.destroy()

# Save: the folder and name the app set, and Files' overwrite question.
d = dialog("save", Gtk.FileChooserAction.SAVE, ("_Save", Gtk.ResponseType.ACCEPT))
d.set_do_overwrite_confirmation(True)
d.set_current_folder(DIR)
d.set_current_name("draft.txt")
r = d.run()
req = last_request()
check("save: the request", req.get("kind") == "save" and req.get("currentFolder") == DIR
      and req.get("currentName") == "draft.txt" and req.get("confirmOverwrite") is True, req)
check("save: the response and the file", r == Gtk.ResponseType.ACCEPT and d.get_filename() == DIR + "/new.txt", (r, d.get_filename()))
check("save: the name", d.get_current_name() == "new.txt", d.get_current_name())
d.destroy()

# Save with the app's own overwrite question, and set_filename's folder and name.
d = dialog("save-own-question", Gtk.FileChooserAction.SAVE, ("_Save", Gtk.ResponseType.OK))
d.set_do_overwrite_confirmation(False)
d.set_filename(DIR + "/a.txt")
r = d.run()
req = last_request()
check("save, own question: Files doesn't ask", req.get("confirmOverwrite") is False, req)
check("save, set_filename: folder and name", req.get("currentFolder") == DIR and req.get("currentName") == "a.txt", req)
check("save, OK button: run returns OK", r == Gtk.ResponseType.OK, r)
d.destroy()

# A folder.
d = dialog("folder", Gtk.FileChooserAction.SELECT_FOLDER, ("_Select", Gtk.ResponseType.ACCEPT))
r = d.run()
check("folder: the request asks for a folder", last_request().get("directory") is True, last_request())
check("folder: the folder", r == Gtk.ResponseType.ACCEPT and d.get_filename() == DIR + "/sub", d.get_filename())
check("folder: the current folder is the one chosen", d.get_current_folder() == DIR + "/sub", d.get_current_folder())
d.destroy()

# Several files.
d = dialog("multiple")
d.set_select_multiple(True)
d.run()
check("multiple: asked for several", last_request().get("multiple") is True)
check("multiple: both files", d.get_filenames() == [DIR + "/a.txt", DIR + "/b.txt"], d.get_filenames())
d.destroy()

# Cancel.
d = dialog("cancel")
r = d.run()
check("cancel: run returns cancel", r == Gtk.ResponseType.CANCEL, r)
check("cancel: no file", d.get_filename() is None, d.get_filename())
d.destroy()

# Filters, choices, and the extra widget's check button and combo.
d = dialog("choices")
for name, pattern in (("Text", "*.txt"), ("Images", "*.png")):
    f = Gtk.FileFilter()
    f.set_name(name)
    f.add_pattern(pattern)
    d.add_filter(f)
d.add_choice("encoding", "Encoding", ["utf8", "utf16"], ["UTF-8", "UTF-16"])
d.set_choice("encoding", "utf8")
d.add_choice("bom", "Byte order mark", None, None)
d.run()
req = last_request()
names = [f["name"] for f in req.get("filters", [])]
check("choices: the filters", names == ["Text", "Images"] and req.get("currentFilter") == 0, req.get("filters"))
check("choices: the filter rules", req["filters"][0]["rules"] == [{"type": 0, "pattern": "*.txt"}], req["filters"][0])
labels = [(c["label"], c["value"], [o["label"] for o in c["options"]]) for c in req.get("choices", [])]
check("choices: the app's", labels == [("Encoding", "utf8", ["UTF-8", "UTF-16"]), ("Byte order mark", "false", [])], labels)
check("choices: the chosen filter", d.get_filter().get_name() == "Images", d.get_filter().get_name())
check("choices: the chosen choice", d.get_choice("encoding") == "utf16", d.get_choice("encoding"))
check("choices: the chosen check", d.get_choice("bom") == "true", d.get_choice("bom"))
d.destroy()

# An extra widget of the app's own: its check button and combo.
d = dialog("extra")
box = Gtk.Box(spacing=6)
check_button = Gtk.CheckButton(label="Open _read-only")
label = Gtk.Label(label="_Line ending:")
combo = Gtk.ComboBoxText()
for text in ("Unix", "Windows", "Mac"):
    combo.append_text(text)
combo.set_active(0)
label.set_mnemonic_widget(combo)
for w in (check_button, label, combo):
    box.pack_start(w, False, False, 0)
box.show_all()
d.set_extra_widget(box)
d.run()
labels = [(c["label"], c["value"], [o["label"] for o in c["options"]]) for c in last_request().get("choices", [])]
check("extra: its check button and combo as choices", labels == [
    ("Open read-only", "false", []), ("Line ending", "0", ["Unix", "Windows", "Mac"])], labels)
check("extra: the check button", check_button.get_active() is True)
check("extra: the combo", combo.get_active() == 2, combo.get_active())
d.destroy()

# An extra widget laid out in a grid (Geany): the label left of the combo
# names it; a list in groups (a tree) is left out; a stock button's label.
d = Gtk.FileChooserDialog(title="grid", action=Gtk.FileChooserAction.OPEN)
d.add_button(Gtk.STOCK_CANCEL, Gtk.ResponseType.CANCEL)
d.add_button(Gtk.STOCK_OPEN, Gtk.ResponseType.ACCEPT)
grid = Gtk.Grid()
types = Gtk.ComboBoxText()
for text in ("Detect", "C", "Python"):
    types.append_text(text)
types.set_active(0)
grid.attach(Gtk.Label(label="Set filetype:"), 0, 0, 1, 1)
tooltip_box = Gtk.EventBox()
tooltip_box.add(types)
grid.attach(tooltip_box, 1, 0, 1, 1)
tree = Gtk.TreeStore(str)
group = tree.append(None, ["West European"])
tree.append(group, ["ISO-8859-1"])
grouped = Gtk.ComboBox.new_with_model(tree)
grid.attach(Gtk.Label(label="Set encoding:"), 0, 1, 1, 1)
grid.attach(grouped, 1, 1, 1, 1)
grid.show_all()
d.set_extra_widget(grid)
d.run()
req = last_request()
labels = [(c["label"], c["value"], [o["label"] for o in c["options"]]) for c in req.get("choices", [])]
check("grid: the combo by its row's label, the grouped list left out", labels == [("Set filetype", "0", ["Detect", "C", "Python"])], labels)
check("grid: the chosen entry", types.get_active() == 1, types.get_active())
check("grid: a stock button's label", req.get("acceptLabel") == "_Open", req.get("acceptLabel"))
d.destroy()

# An app's own accept button (not a stock id), the default.
d = Gtk.FileChooserDialog(title="own-button", action=Gtk.FileChooserAction.OPEN)
d.add_button("_Cancel", Gtk.ResponseType.CANCEL)
d.add_button("_Import", 7)
d.set_default_response(7)
r = d.run()
check("own button: run returns its id", r == 7, r)
check("own button: its label", last_request().get("acceptLabel") == "_Import", last_request())
d.destroy()

# An app's own subclass of the dialog (gtkmm apps make one).
class AppDialog(Gtk.FileChooserDialog):
    pass


d = AppDialog(title="subclass", action=Gtk.FileChooserAction.OPEN)
d.add_button("_Open", Gtk.ResponseType.ACCEPT)
d.mapped = False
d.connect("map", lambda w: setattr(w, "mapped", True))
r = d.run()
check("subclass: answered by Files", r == Gtk.ResponseType.ACCEPT and d.get_filename() == DIR + "/a.txt" and not d.mapped,
      (r, d.get_filename(), d.mapped))
d.destroy()

# A file chooser button (preferences windows): its own dialog, a folder.
button = Gtk.FileChooserButton(title="button", action=Gtk.FileChooserAction.SELECT_FOLDER)
holder = Gtk.Window()
holder.add(button)
holder.show_all()
chosen = []
button.connect("file-set", lambda b: chosen.append(b.get_filename()))
GLib.idle_add(lambda: button.get_children()[0].clicked() and False)
pump_until(lambda: chosen)
check("button: the folder Files chose", chosen == [DIR + "/sub"], chosen)
holder.destroy()

# GtkFileChooserNative without the portal (GTK_USE_PORTAL unset): the
# dialog it falls back to is Files too.
native = Gtk.FileChooserNative(title="native", action=Gtk.FileChooserAction.OPEN)
answers = []
native.connect("response", lambda n, r: answers.append((r, n.get_filename())))
native.show()
pump_until(lambda: answers)
check("native without the portal: Files answers", answers == [(Gtk.ResponseType.ACCEPT, DIR + "/a.txt")], answers)
native.destroy()

# The same dialog shown again picks again.
d = dialog("open")
d.run()
d.hide()
d.set_title("again")
r = d.run()
check("again: a second pick from the same dialog", r == Gtk.ResponseType.ACCEPT and d.get_filename() == DIR + "/b.txt", d.get_filename())
d.destroy()

# Destroyed during the pick: Files is told to close it.
d = dialog("never")
d.show()
# The pick starts when the main loop is idle, so the wait is for the request
# itself: a dialog destroyed before that never asked, and has nothing to close.
pump_until(lambda: last_request().get("title") == "never")
pending = last_request().get("id")
d.destroy()
pump_until(lambda: any(e.get("close") == pending for e in entries()))
check("destroyed: the pick had started", last_request().get("title") == "never", last_request().get("title"))
check("destroyed: Files closes the pick", any(e.get("close") == pending for e in entries()), entries()[-2:])

# Answers the real Files never gives: none is taken as a choice.
for title in ("truncated", "not-object", "no-uris", "uri-number", "not-uri", "junk-1mb"):
    d = dialog(title)
    r = d.run()
    check("bad answer is a cancel: " + title, r == Gtk.ResponseType.CANCEL and not d.mapped, (r, d.mapped))
    d.destroy()

# Members of the wrong type are passed over; the files still count.
d = dialog("bad-types")
named = Gtk.FileFilter()
named.set_name("Text")
d.add_filter(named)
r = d.run()
check("bad types: still the files", r == Gtk.ResponseType.ACCEPT and d.get_filename() == DIR + "/a.txt", (r, d.get_filename()))
d.destroy()

# A well-formed answer of 1 MB is still the answer.
d = dialog("answer-1mb")
r = d.run()
check("1 MB answer: the file", r == Gtk.ResponseType.ACCEPT and d.get_filename() == DIR + "/a.txt", (r, d.get_filename()))
d.destroy()

# A name that isn't UTF-8 comes back as the bytes it is.
d = dialog("bytes")
r = d.run()
check("a name that isn't UTF-8", r == Gtk.ResponseType.ACCEPT
      and d.get_filename() == os.fsdecode(b"/tmp/karchy-gtk3/caf\xe9.txt"), (r, d.get_filename()))
d.destroy()

# A folder that isn't UTF-8 can't be named to Files: it opens at its usual
# place, and the pick is still Files'.
odd = os.fsdecode(b"/tmp/karchy-gtk3/caf\xe9")
os.makedirs(odd, exist_ok=True)
d = dialog("open")
d.set_current_folder(odd)
r = d.run()
check("a folder that isn't UTF-8: still Files", r == Gtk.ResponseType.ACCEPT and not d.mapped
      and last_request().get("currentFolder") == "", (r, d.mapped, last_request().get("currentFolder")))
d.destroy()

# A person slower than the wait for Files to take the pick is waited for.
d = dialog("slow")
r = d.run()
check("slow: the answer when the person is done", r == Gtk.ResponseType.ACCEPT and not d.mapped, (r, d.mapped))
d.destroy()

# Files holds the name but never takes the pick: after a few seconds the pick
# is taken back and GTK's dialog shows; Files' late answer changes nothing.
d = dialog("silent")
d.connect("map", lambda w: GLib.timeout_add(100, lambda: w.response(Gtk.ResponseType.CANCEL) and False))
started = time.time()
r = d.run()
waited = time.time() - started
pending = last_request().get("id")
check("silent: GTK's dialog after the wait", d.mapped and r == Gtk.ResponseType.CANCEL and 4 < waited < 7, (d.mapped, r, waited))
check("silent: no grab left", Gtk.grab_get_current() is None)
check("silent: Files is told to close the pick", any(e.get("close") == pending for e in entries()), entries()[-2:])
got = []
d.connect("response", lambda w, r: got.append(r))
pump(3.0)
check("silent: the late answer goes nowhere", got == [], got)
d.destroy()

# Files goes away during the pick: GTK's own dialog, so the app gets an answer.
d = dialog("leave")
d.connect("map", lambda w: GLib.timeout_add(100, lambda: w.response(Gtk.ResponseType.CANCEL) and False))
r = d.run()
check("Files leaves: GTK's dialog appeared and answered", d.mapped and r == Gtk.ResponseType.CANCEL, (d.mapped, r))
d.destroy()
stop_stub()

# Files isn't there: GTK's own dialog.
d = dialog("open")
d.connect("map", lambda w: GLib.timeout_add(100, lambda: w.response(Gtk.ResponseType.CANCEL) and False))
r = d.run()
check("no Files: GTK's dialog", d.mapped and r == Gtk.ResponseType.CANCEL, (d.mapped, r))
d.destroy()

print("ALL PASS" if failures == 0 else "%d FAILED" % failures)
sys.exit(1 if failures else 0)
