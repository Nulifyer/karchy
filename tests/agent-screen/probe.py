"""Logs what reaches it: clicks with their place, count and modifiers, drags,
the wheel, dropped text and typed text. GTK 3, so it runs on Wayland and X11
(GDK_BACKEND). `probe.py drop` is a second program to drag text between."""

import sys

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, Gtk


def say(*words):
    print(*words, flush=True)


window = Gtk.Window(title="Probe " + (sys.argv[1] if len(sys.argv) > 1 else "main"))
window.set_default_size(900, 600)
box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
window.add(box)
area = Gtk.EventBox()
area.add_events(Gdk.EventMask.ALL_EVENTS_MASK)
area.set_size_request(-1, 300)
MODIFIERS = ((Gdk.ModifierType.SHIFT_MASK, "shift"), (Gdk.ModifierType.CONTROL_MASK, "ctrl"), (Gdk.ModifierType.MOD1_MASK, "alt"))


def pressed(_, e):
    kind = {Gdk.EventType.BUTTON_PRESS: "press", Gdk.EventType._2BUTTON_PRESS: "double"}.get(e.type)
    if kind:
        say(kind, e.button, int(e.x), int(e.y), *[n for m, n in MODIFIERS if e.state & m])


def scrolled(_, e):
    if e.direction == Gdk.ScrollDirection.SMOOTH:
        say("scroll", round(e.delta_x, 1), round(e.delta_y, 1))
    else:
        say("scroll", e.direction.value_nick)


area.connect("button-press-event", pressed)
area.connect("button-release-event", lambda _, e: say("release", e.button, int(e.x), int(e.y)))
area.connect("scroll-event", scrolled)
area.connect("motion-notify-event", lambda _, e: e.state & Gdk.ModifierType.BUTTON1_MASK and say("dragging", int(e.x), int(e.y)))
box.pack_start(area, False, False, 0)
source = Gtk.EventBox()
source.add(Gtk.Label(label="Drag from here"))
source.drag_source_set(Gdk.ModifierType.BUTTON1_MASK, [], Gdk.DragAction.COPY)
source.drag_source_add_text_targets()
source.connect("drag-data-get", lambda w, c, data, *_: data.set_text("carried", -1))
source.set_size_request(-1, 60)
box.pack_start(source, False, False, 0)
target = Gtk.EventBox()
target.add(Gtk.Label(label="Drop it here"))
target.drag_dest_set(Gtk.DestDefaults.ALL, [], Gdk.DragAction.COPY)
target.drag_dest_add_text_targets()
target.connect("drag-data-received", lambda w, c, x, y, data, *_: say("dropped", data.get_text()))
target.set_size_request(-1, 60)
box.pack_start(target, False, False, 0)
text = Gtk.TextView()
text.get_buffer().connect("changed", lambda b: say("text", repr(b.get_text(b.get_start_iter(), b.get_end_iter(), True))))
text.connect("key-press-event", lambda _, e: say("key", Gdk.keyval_name(e.keyval), *[n for m, n in MODIFIERS if e.state & m]) if e.state & Gdk.ModifierType.CONTROL_MASK or Gdk.keyval_name(e.keyval).startswith("F") else None)
box.pack_start(text, True, True, 0)
window.connect("destroy", Gtk.main_quit)
window.show_all()
text.grab_focus()
Gtk.main()
