"""A GTK 3 window with one of each thing to click. Every app here named
form… has the same ones, and says HIT and what was used."""

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import Gio, Gtk


def hit(what):
    print("HIT", what, flush=True)


window = Gtk.Window(title="Form", default_width=700, default_height=450)
box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
window.add(box)
button = Gtk.Button(label="Press main")
button.connect("clicked", lambda _: hit("main"))
box.pack_start(button, False, False, 0)


def dialog(_):
    inner = Gtk.Dialog(title="Form dialog", transient_for=window, modal=True, default_width=360, default_height=160)
    confirm = inner.add_button("Confirm here", 1)
    confirm.connect("clicked", lambda _: (hit("dialog"), inner.destroy()))
    inner.show_all()


button = Gtk.Button(label="Open dialog")
button.connect("clicked", dialog)
box.pack_start(button, False, False, 0)
action = Gio.SimpleAction.new("pick", None)
action.connect("activate", lambda *_: hit("menu"))
actions = Gio.SimpleActionGroup()
actions.add_action(action)
window.insert_action_group("win", actions)
menu = Gtk.Menu()
for name in ("First item", "Second item", "Third item"):
    entry = Gtk.MenuItem(label=name)
    if name == "Second item":
        entry.connect("activate", lambda _: hit("menu"))
    menu.append(entry)
menu.show_all()
choices = Gtk.MenuButton(label="Choices", popup=menu)
box.pack_start(choices, False, False, 0)
field = Gtk.Entry(placeholder_text="Name field")
field.get_accessible().set_name("Name field")
field.connect("changed", lambda f: hit("text " + f.get_text()))
box.pack_start(field, False, False, 0)
row = Gtk.Box(halign=Gtk.Align.START, margin=24)
icon = Gtk.Button.new_from_icon_name("window-close-symbolic", Gtk.IconSize.MENU)
icon.get_accessible().set_name("Tiny icon")
icon.connect("clicked", lambda _: hit("icon"))
row.pack_start(icon, False, False, 0)
box.pack_start(row, False, False, 0)
check = Gtk.CheckButton(label="Remember it")
check.connect("toggled", lambda c: hit("check"))
box.pack_start(check, False, False, 0)
off = Gtk.Button(label="Never this", sensitive=False)
box.pack_start(off, False, False, 0)
window.connect("destroy", Gtk.main_quit)
window.show_all()
Gtk.main()
