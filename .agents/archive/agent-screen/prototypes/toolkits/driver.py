import subprocess,sys,os,time,json,signal,http.server,threading
S,X,name=sys.argv[1:4]; cmd=sys.argv[4:]; P=S+"/plain"; log=open(f"{X}/{name}.log","w+")
class H(http.server.SimpleHTTPRequestHandler):
    def __init__(s,*a): super().__init__(*a,directory=X+"/web")
    def do_GET(s):
        if "HIT_" in s.path: log.write("HIT "+s.path.split("_")[1]+"\n"); log.flush(); s.send_response(204); s.end_headers()
        else: super().do_GET()
    def log_message(s,*a): pass
if "PORT" in " ".join(cmd):
    h=http.server.ThreadingHTTPServer(("127.0.0.1",0),H); threading.Thread(target=h.serve_forever,daemon=True).start(); cmd=[c.replace("PORT",str(h.server_port)) for c in cmd]
p=subprocess.Popen(cmd,stdout=log,stderr=log,start_new_session=True)
run=lambda *a,**k:subprocess.run(a,capture_output=True,text=True,timeout=15,**k).stdout
TREE=r'''
import gi; gi.require_version("Atspi","2.0"); from gi.repository import Atspi
Atspi.init(); C=Atspi.CoordType
def ext(n,c):
    try: e=n.get_component_iface().get_extents(c); return [e.x,e.y,e.width,e.height]
    except Exception: return None
def walk(n,top,d,tk):
    if n is None or d>40: return
    try:
        if d==1: top=(ext(n,C.SCREEN),)
        if n.get_name() and n.get_state_set().contains(Atspi.StateType.SHOWING): print("\t".join(map(str,(n.get_name(),n.get_role_name(),ext(n,C.WINDOW),ext(n,C.SCREEN),top,tk))))
        for i in range(n.get_child_count()): walk(n.get_child_at_index(i),top,d+1,tk)
    except Exception: pass
k=Atspi.get_desktop(0)
for i in range(k.get_child_count()):
    a=k.get_child_at_index(i)
    if a and "portal" not in (a.get_name() or ""): walk(a,None,0,a.get_toolkit_name())
'''
ACT=r'''
import gi,sys; gi.require_version("Atspi","2.0"); from gi.repository import Atspi
Atspi.init()
def w(n):
    if n is None: return
    if n.get_name()==sys.argv[1]:
        a=n.get_action_iface()
        if a and a.get_n_actions(): a.do_action(0); sys.exit()
    for i in range(n.get_child_count()): w(n.get_child_at_index(i))
w(Atspi.get_desktop(0))
'''
def items():
    try: return [l.split("\t") for l in run("python3","-c",TREE).splitlines() if l.count("\t")==5]
    except subprocess.TimeoutExpired: return []
def ocr(label,tag,near=None):
    return ocr1(label,tag,near,['-resize','200%','-negate','-lat','40x40+8%','-negate']) or ocr1(label,tag,near,['-threshold','45%','-resize','200%'])
def ocr1(label,tag,near,prep):
    f=f"{X}/shots4/{name}-{tag}.png"; t=f"{X}/shots4/.{name}.png"; run("grim",f); ox=oy=0; crop=[]
    if near: ox,oy=max(0,near[0]-160),max(0,near[1]-45); crop=["-crop",f"320x90+{ox}+{oy}","+repage"]
    dark=float(run("magick",f,*crop,"-colorspace","gray","-format","%[fx:mean]","info:") or 1)<.5
    run("magick",f,*crop,"-colorspace","gray",*(["-negate"] if dark else []),*prep,t)
    L=[l.split("\t") for l in run("tesseract",t,"-","--psm","11","tsv").splitlines()[1:]]; L=[w for w in L if len(w)==12 and float(w[10])>30]; ws=label.split()
    for i in range(len(L)-len(ws)+1):
        if [w[11] for w in L[i:i+len(ws)]]==ws:
            a,b=L[i],L[i+len(ws)-1]; return (ox+(int(a[6])+int(b[6])+int(b[8]))//4,oy+(int(a[7])+int(a[9])//2)//2)
def hits(): log.flush(); return open(log.name).read().count("HIT ")
def click(x,y): run(S+"/k4/mouse","1280","720","move",str(x-6),str(y-3),"wait","40","move",str(x-2),str(y),"wait","40","move",str(x),str(y),"wait","80","down","1","wait","60","up","1"); time.sleep(.9)
def find(label):
    c=[i for i in items() if i[0].strip()==label]; c.sort(key=lambda i:i[1] in("label","static","text leaf")); return c[0] if c else None
def pt(i):
    w,s,t=eval(i[2]),eval(i[3]),eval(i[4])
    if not w or not t or not t[0] or w[2]<=0: return None
    t=t[0]; b=s if i[5].lower().startswith("qt") else w
    if t[0] or t[1]: b=s; ox=oy=0
    elif t[2]<1200: ox,oy=(1280-t[2])//2,(720-t[3])//2
    else: ox=oy=0
    return (ox+b[0]+b[2]//2,oy+b[1]+b[3]//2)
res={}
def step(key,label,typ=None):
    i=find(label); a=pt(i) if i else None; role,tk=(i[1],i[5]) if i else ("",""); b=hits(); how="listed"; p=a
    if i and tk=="gtk" and "menu item" in role: a=None
    if a is None: p=ocr(label,key); how="text"
    elif tk=="GTK" and role not in("text","entry"):
        p=ocr(label,key,a); how="listed+text"
        if not p: how="app press"; run("python3","-c",ACT,label); time.sleep(.6)
    else: run("grim",f"{X}/shots4/{name}-{key}.png")
    if p: click(*p)
    if p and typ: run("wtype","-s","200",typ); time.sleep(.3)
    res[key]=dict(ok=hits()>b,how=how if (p or how=="app press") else "not found",p=p,tk=tk,role=role)
time.sleep(float(os.environ.get("WAIT","3"))); keep=subprocess.Popen([S+"/k4/mouse","1280","720","move","900","600","wait","80000"]); run(P+"/win","m","Probe"); time.sleep(1)
step("main","Press main"); 
for key,opener,label in (("dialog","Open dialog","Confirm here"),("menu","Choices","Second item")):
    i=find(opener); a=(pt(i) if i else None) or ocr(opener,"o"+key)
    if key=="menu" and a is None: a=ocr("First item","omenu2")
    if a: click(*a); time.sleep(.5)
    step(key,label); run("wtype","-k","Escape"); time.sleep(.4)
step("text","Name field",typ="abc")
if "gtk4" in name or "adw" in name: step("icon","Tiny icon")
print("RES "+json.dumps({"name":name,**res}),flush=True)
keep.kill()
try: os.killpg(p.pid,signal.SIGTERM)
except Exception: pass
