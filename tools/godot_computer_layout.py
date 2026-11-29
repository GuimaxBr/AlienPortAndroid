"""Extract authored computer services and turret bindings without changing mission_layout."""
import hashlib,json,zipfile,os,re,io
from pathlib import Path
from godot_export import read_entry,require,xyz,lump
from godot_map_events import extract
from godot_map_audit import rows
from godot_skeletal_export import reader
from studio_animation import skeleton,attachments,global_pose,rotate
from godot_ambient_audio import pairs
from collect_preview_materials import normal
def mail_content(name,read):
    if not re.fullmatch(r"[a-zA-Z0-9_]{1,100}",name):return {}
    attempts=[]
    for language in ("brazilian","portuguese","english"):
        path="resource/mail/"+name.lower()+"_"+language+".txt"
        raw=read(path)
        attempts.append({"path":path,"bytes":len(raw) if raw else 0})
        if not raw or len(raw)>256*1024:continue
        if raw.startswith((b"\xff\xfe",b"\xfe\xff")):
            raw=raw.decode("utf-16","replace").encode("utf-8")
        elif raw[:128].count(b"\0")>20:
            raw=raw.decode("utf-16-le","replace").encode("utf-8")
        tree=pairs(raw.rstrip(b"\0"))
        attempts[-1]["roots"]=[k for k,v in tree][:8]
        kv=next(({k.lower():v for k,v in node} for _,node in tree if isinstance(node,list) and any(k.lower().startswith("mailsubject") for k,v in node)),{})
        if not kv:kv={k.lower():v for k,v in tree if isinstance(v,str)}
        if not kv:continue
        def plain(key):
            v=kv.get(key.lower(),"")
            return v.replace("\\n","\n").replace("\\t","\t").replace('\\"','"')[:16000] if isinstance(v,str) else ""
        messages=[]
        for i in range(1,5):
            subject=plain("MailSubject"+str(i))
            if not subject:continue
            messages.append({"from":plain("MailFrom"+str(i)),"date":plain("MailDate"+str(i)),"subject":subject,"body":"\n\n".join(v for a in "ABCD" if (v:=plain("MailBody"+str(i)+a))),"image":plain("MailBody"+str(i)+"Image")})
        if messages:return {"path":path,"language":language,"account":plain("MailAccountName"),"messages":messages}
    return {"missing":True,"messages":[],"attempts":attempts}

def stage_computers(apk,destination,game=None):
    destination=Path(destination)
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    require(json.loads((destination/"map_info.json").read_text())["map_sha256"]==digest,"map mismatch")
    panels={p["id"]:p for p in extract(data,extended=True)["panels"]}
    computers=[];turrets=[]
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    local=reader(game,mail=True)
    embedded={}
    pak=bytes(lump(data,40,1))
    if pak:
        with zipfile.ZipFile(io.BytesIO(pak)) as z:
            for e in z.infolist()[:8192]:
                name=normal(e.filename)
                if name and name.startswith("resource/mail/") and name.endswith(".txt") and e.file_size<=256*1024:
                    embedded[name]=z.read(e)
    def read(path):return embedded.get(path) or local(path)
    for i,(row,_) in enumerate(rows(data)):
        cls=row.get("classname")
        keys={k.lower():v for k,v in row.items() if not k.startswith("On") and k.lower() not in ("hammerid","classname")}
        if cls=="trigger_asw_computer_area" and i in panels:
            computers.append(dict(panels[i],keys=keys,mail=mail_content(keys.get("mailfile",""),read)))
        if cls=="asw_remote_turret":
            mdl=read(row.get("model","").lower())
            require(mdl,"turret model absent")
            bones=skeleton(mdl);bind=global_pose(bones,[(b["pos"],b["quat"]) for b in bones])
            sockets={}
            for name,a in attachments(mdl,bones).items():
                if name not in ("camera","muzzle"):continue
                pos,q=bind[a["bone"]];m=a["matrix"]
                p=rotate(q,(m[3],m[7],m[11]))
                sockets[name]=xyz(tuple(pos[k]+p[k] for k in range(3)))
            turrets.append({"id":i,"name":row.get("targetname",""),"keys":keys,"sockets":sockets})
    report=json.loads(json.dumps({"map_sha256":digest,"computers":computers,"turrets":turrets}))
    p=destination/"computer_layout.json"
    if p.exists():require(json.loads(p.read_text())==report,"existing computer layout differs")
    else:
        with p.open("x",encoding="utf-8") as f:json.dump(report,f,ensure_ascii=True)
    return report
