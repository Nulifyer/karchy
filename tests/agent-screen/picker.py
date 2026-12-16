"""A button that opens a file dialog, which GTK 4 asks the portal for."""

import gi

gi.require_version("Gtk", "4.0")
from gi.repository import Gtk


def activate(app):
    window = Gtk.ApplicationWindow(application=app, title="Picker", default_width=700, default_height=450)
    button = Gtk.Button(label="Choose file")
    button.connect("clicked", lambda *_: Gtk.FileDialog(title="Pick one").open(window, None, lambda *_: print("picked", flush=True)))
    window.set_child(button)
    window.present()


app = Gtk.Application(application_id="org.example.Picker")
app.connect("activate", activate)
app.run([])
