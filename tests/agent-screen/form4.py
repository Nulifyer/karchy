"""The form in GTK 4, or libadwaita with `form4.py adw`. Its padding puts the
places GTK 4 tells of beside where things are."""

import sys

import gi

gi.require_version("Gtk", "4.0")
from gi.repository import Gio, Gtk

adw = len(sys.argv) > 1
if adw:
    gi.require_version("Adw", "1")
    from gi.repository import Adw


def hit(what):
    print("HIT", what, flush=True)


def activate(app):
    window = (Adw if adw else Gtk).ApplicationWindow(application=app, title="Form", default_width=700, default_height=450)
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
    box.add_css_class("padded")
    if adw:
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        outer.append(Adw.HeaderBar())
        outer.append(box)
        window.set_content(outer)
    else:
        window.set_child(box)
    css = Gtk.CssProvider()
    css.load_from_string(".padded { padding: 12px; } .row { padding: 24px; } .tiny { padding: 0; min-width: 20px; min-height: 20px; }")
    Gtk.StyleContext.add_provider_for_display(window.get_display(), css, 900)

    def add(text, used, **more):
        button = Gtk.Button(label=text, **more)
        button.connect("clicked", used)
        box.append(button)

    def dialog(_):
        if adw:
            inner = Adw.AlertDialog(heading="Form dialog")
            inner.add_response("yes", "Confirm here")
            inner.connect("response", lambda *_: hit("dialog"))
            inner.present(window)
            return
        inner = Gtk.Window(title="Form dialog", transient_for=window, modal=True, default_width=360, default_height=160)
        confirm = Gtk.Button(label="Confirm here", halign=Gtk.Align.END, valign=Gtk.Align.END)
        confirm.connect("clicked", lambda _: (hit("dialog"), inner.close()))
        inner.set_child(confirm)
        inner.present()
    add("Press main", lambda _: hit("main"))
    add("Open dialog", dialog)
    action = Gio.SimpleAction.new("pick", None)
    action.connect("activate", lambda *_: hit("menu"))
    window.add_action(action)
    menu = Gio.Menu()
    menu.append("First item", None)
    menu.append("Second item", "win.pick")
    menu.append("Third item", None)
    box.append(Gtk.MenuButton(label="Choices", menu_model=menu))
    field = Gtk.Entry(placeholder_text="Name field")
    field.update_property([Gtk.AccessibleProperty.LABEL], ["Name field"])
    field.connect("changed", lambda f: hit("text " + f.get_text()))
    box.append(field)
    row = Gtk.Box(halign=Gtk.Align.START)
    row.add_css_class("row")
    icon = Gtk.Button(icon_name="window-close-symbolic")
    icon.add_css_class("tiny")
    icon.update_property([Gtk.AccessibleProperty.LABEL], ["Tiny icon"])
    icon.connect("clicked", lambda _: hit("icon"))
    row.append(icon)
    box.append(row)
    check = Gtk.CheckButton(label="Remember it")
    check.connect("toggled", lambda _: hit("check"))
    box.append(check)
    add("Never this", lambda _: hit("never"), sensitive=False)
    window.present()


app = (Adw if adw else Gtk).Application(application_id="org.example.Form" + ("Adw" if adw else ""))
app.connect("activate", activate)
app.run([])
