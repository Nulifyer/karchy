import sys
S,X,name=sys.argv[1:4]; src=open(S+"/mx/driver.py").read().split("res={}")[0]   # driver.py's own lookup and click code, unchanged
src=src.replace('P=S+"/plain"; log=open(f"{X}/{name}.log","w+")','P=S+"/plain"; log=open(f"{X}/{name}.log","w+")')
import os; os.makedirs(X+"/shots4",exist_ok=True); exec(src)
def H(): log.flush(); return [l.strip() for l in open(log.name) if "HIT" in l]
def go(label,ocrs=False):
    i=find(label); a=pt(i) if i else None; b=len(H()); how="listed" if a else "none"
    if a is None or ocrs: a=ocr(label,"t"); how="text"
    if a: click(*a)
    print("RES",name,"| asked:",repr(label),"| item:",i and i[:5],"| how:",how,"| clicked:",a,"| app got:",H()[b:],flush=True)
time.sleep(4); keep=subprocess.Popen([S+"/k4/mouse","1280","720","move","900","600","wait","60000"]); time.sleep(1)
for s in os.environ["STEPS"].split("|"):
    k,_,v=s.partition(":")
    if k=="max": run(P+"/win","m",v); time.sleep(1)
    elif k=="go": go(v)
    elif k=="ocr": go(v,True)
    elif k=="shot": run("grim",f"{X}/{name}-{v}.png")
    elif k=="list": print("RES",[ (i[0],i[1]) for i in items()])
keep.kill(); os.killpg(p.pid,9)
