"""Bounded Source 1 binary DMX particle inventory for the private mission.
Format reference: https://www.source2.wiki/FileFormats/dmx
No engine code or binary PCF assets are copied.
"""
import hashlib
import json
import math
import os
import re
import struct
import zipfile
from pathlib import Path
from collect_preview_materials import safe_file
from godot_export import require,read_entry
from godot_map_events import extract
from godot_skeletal_export import reader

MAX_FILE=8*1024*1024

def parse_pcf(raw):
    require(0<len(raw)<=MAX_FILE,"PCF size")
    match=re.match(rb"<!-- dmx encoding binary ([1-5]) format pcf [0-9]+ -->\r?\n\x00",raw)
    require(match is not None,"unsupported PCF header")
    version=int(match[1]);p=match.end()
    def take(n):
        nonlocal p
        require(0<=n<=len(raw)-p,"PCF truncated")
        v=raw[p:p+n];p+=n;return v
    def number(fmt):return struct.unpack("<"+fmt,take(struct.calcsize("<"+fmt)))[0]
    def string():
        nonlocal p
        end=raw.find(b"\0",p,min(len(raw),p+8193))
        require(end>=p,"PCF string")
        v=raw[p:end].decode("utf-8","replace");p=end+1;return v
    strings=[]
    if version>=2:
        count=number("i" if version>=4 else "H")
        require(0<=count<=100000,"PCF string count")
        strings=[string() for _ in range(count)]
    def ref():
        if version==1:return string()
        i=number("i" if version==5 else "h")
        require(0<=i<len(strings),"PCF string ref")
        return strings[i]
    count=number("i")
    require(0<count<=16000,"PCF element count")
    elements=[]
    for _ in range(count):
        cls=ref();name=ref() if version>=4 else string();take(16)
        elements.append({"cls":cls,"name":name,"attrs":{}})
    def value(kind,array=False):
        if kind==1:
            index=number("i")
            if index==-2:take(16);return -1
            require(-1<=index<count,"PCF element ref")
            return index
        if kind==2:return number("i")
        if kind==3:
            x=number("f");require(math.isfinite(x),"PCF nonfinite");return x
        if kind==4:return bool(number("B"))
        if kind==5:return ref() if version>=4 and not array else string()
        if kind==6:
            n=number("i");take(n);return None
        if kind==7:
            if version<=2:take(16);return None
            return number("i")/10000
        if kind==8:return list(take(4))
        widths={9:2,10:3,11:4,12:3,13:4,14:16}
        require(kind in widths,"PCF attr type")
        v=list(struct.unpack("<"+"f"*widths[kind],take(4*widths[kind])))
        require(all(math.isfinite(x) for x in v),"PCF nonfinite vector")
        return v
    budget=0
    for el in elements:
        n=number("i")
        require(0<=n<=512,"PCF attribute count")
        for _ in range(n):
            key=ref();kind=number("B")
            budget+=1
            if 15<=kind<=28:
                m=number("i");budget+=m
                require(0<=m<=16000 and budget<=500000,"PCF array budget")
                v=[value(kind-14,True) for _ in range(m)]
            else:v=value(kind)
            require(budget<=500000,"PCF budget")
            el["attrs"][key]=v
    require(p==len(raw) or not any(raw[p:]),"PCF trailing bytes")
    return elements

def definitions(elements,names):
    by_name={e["name"]:i for i,e in enumerate(elements) if e["cls"]=="DmeParticleSystemDefinition"}
    out={}
    def node(i,seen,depth):
        if not isinstance(i,int) or i<0 or i>=len(elements) or i in seen or depth>5:return None
        seen=seen|{i};el=elements[i]
        attrs={}
        for k,v in el["attrs"].items():
            if k.lower() in ("renderers","operators","initializers","emitters","children","forces","constraints") and isinstance(v,list):
                attrs[k]=[q for j in v[:64] if (q:=node(j,seen,depth+1)) is not None]
            elif k.lower()=="child" and isinstance(v,int):
                attrs[k]=node(v,seen,depth+1)
            else:attrs[k]=v
        return {"name":el["name"],"cls":el["cls"],"attrs":attrs}
    for name in names:
        if name in by_name:out[name]=node(by_name[name],set(),0)
    return out

def inventory(game,names):
    read=reader(game,particles=True)
    files={p for p in read.index if p.startswith("particles/") and p.endswith(".pcf")}
    for root in (game/"reactivedrop",game/"swarm"):
        folder=root/"particles"
        if folder.is_dir():
            for p in folder.glob("*.pcf"):
                if safe_file(root,p):files.add(p.relative_to(root).as_posix().lower())
    found={};unsupported=[];scanned=0;total=0
    for path in sorted(files)[:1024]:
        raw=read(path)
        if not raw:continue
        total+=len(raw)
        if total>256*1024*1024:break
        scanned+=1
        hits={name for name in names if name.encode()+b"\0" in raw or b'"'+name.encode()+b'"' in raw}
        if not hits:continue
        try:
            selected=definitions(parse_pcf(raw),hits)
            for name,definition in selected.items():found.setdefault(name,{"file":path,"definition":definition})
        except (ValueError,struct.error) as exc:
            unsupported.append({"file":path,"header":raw[:100].split(b"\0",1)[0].decode("ascii","replace"),"reason":str(exc),"names":sorted(hits)})
    return found,unsupported,scanned

def stage_particles(apk,destination,game=None):
    destination=Path(destination)
    info=json.loads((destination/"map_info.json").read_text(encoding="utf-8"))
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    report=extract(data,extended=True)
    require(report["map_sha256"]==info["map_sha256"],"project map mismatch")
    placements=[e for e in report["environment"] if e["cls"]=="info_particle_system"]
    names={e["keys"].get("effect_name","") for e in placements}-{""}
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    found,unsupported,scanned=inventory(Path(game),names)
    layout=json.loads(json.dumps({"map_sha256":report["map_sha256"],"placements":placements,"definitions":found},allow_nan=False))
    output=destination/"particle_layout.json"
    if output.exists():require(json.loads(output.read_text(encoding="utf-8"))==layout,"existing particle layout differs")
    else:
        with output.open("x",encoding="utf-8") as f:json.dump(layout,f,ensure_ascii=True)
    return {"placements":len(placements),"definitions":found,"missing":sorted(names-set(found)),"unsupported":unsupported,"scanned":scanned}
