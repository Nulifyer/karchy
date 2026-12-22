import sys,gi; gi.require_version("Gtk","4.0"); from gi.repository import Gtk,Gio
adw=len(sys.argv)>1
if adw: gi.require_version("Adw","1"); from gi.repository import Adw
L=lambda t:print("HIT",t,flush=True)
def act(a):
    w=(Adw if adw else Gtk).ApplicationWindow(application=a,title="Probe",default_width=700,default_height=450); b=Gtk.Box(orientation=1,spacing=14)
    if adw: b.append(Adw.HeaderBar()); w.set_content(b)
    else: w.set_child(b)
    k=Gtk.Button(label="Press main"); k.connect("clicked",lambda *_:L("main")); b.append(k)
    def dlg(*_):
        if adw:
            d=Adw.AlertDialog(heading="Probe dialog"); d.add_response("ok","Confirm here"); d.connect("response",lambda *_:L("dialog")); d.present(w); return
        d=Gtk.Window(title="Probe dialog",transient_for=w,modal=True,default_width=360,default_height=160); o=Gtk.Button(label="Confirm here"); o.connect("clicked",lambda *_:(L("dialog"),d.close())); d.set_child(o); d.present()
    o=Gtk.Button(label="Open dialog"); o.connect("clicked",dlg); b.append(o)
    s=Gio.SimpleAction.new("p",None); s.connect("activate",lambda *_:L("menu")); w.add_action(s); m=Gio.Menu(); m.append("First item",None); m.append("Second item","win.p"); m.append("Third item",None)
    b.append(Gtk.MenuButton(label="Choices",menu_model=m)); e=Gtk.Entry(placeholder_text="Name field"); e.update_property([Gtk.AccessibleProperty.LABEL],["Name field"]); e.connect("changed",lambda x:L("text")); b.append(e); 
    css=Gtk.CssProvider(); css.load_from_string('.pad{padding:24px} .tiny{padding:0;min-width:20px;min-height:20px}'); Gtk.StyleContext.add_provider_for_display(w.get_display(),css,900)
    q=Gtk.Box(halign=Gtk.Align.START); q.add_css_class('pad'); t=Gtk.Button(icon_name='window-close-symbolic'); t.add_css_class('tiny'); t.update_property([Gtk.AccessibleProperty.LABEL],['Tiny icon']); t.connect('clicked',lambda *_:L('icon')); q.append(t); b.append(q); w.present()
a=(Adw if adw else Gtk).Application(application_id="org.example.Probe"); a.connect("activate",act); a.run([])
