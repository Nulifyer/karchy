import gi; gi.require_version("Gtk","3.0"); from gi.repository import Gtk
L=lambda t:print("HIT",t,flush=True)
w=Gtk.Window(title="Probe"); w.set_default_size(700,450); b=Gtk.Box(orientation=1,spacing=14); w.add(b)
k=Gtk.Button(label="Press main"); k.connect("clicked",lambda *_:L("main")); b.add(k)
def dlg(*_):
    d=Gtk.Dialog(title="Probe dialog",transient_for=w,modal=True); d.set_default_size(360,160); o=Gtk.Button(label="Confirm here"); o.connect("clicked",lambda *_:(L("dialog"),d.destroy())); d.get_content_area().add(o); d.show_all()
o=Gtk.Button(label="Open dialog"); o.connect("clicked",dlg); b.add(o)
m=Gtk.Menu(); [m.append(i) for i in [Gtk.MenuItem(label=x) for x in("First item","Second item","Third item")]]; m.get_children()[1].connect("activate",lambda *_:L("menu")); m.show_all()
mb=Gtk.MenuButton(label="Choices",popup=m); b.add(mb); e=Gtk.Entry(); e.set_placeholder_text("Name field"); e.get_accessible().set_name("Name field"); e.connect("changed",lambda x:L("text")); b.add(e); w.connect("destroy",Gtk.main_quit); w.show_all(); Gtk.main()
