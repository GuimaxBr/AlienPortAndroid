"""Resolve original mission ambient WAVs from local assets, never distribute them."""
import hashlib
import io
import json
import os
import re
import wave
import zipfile
from pathlib import Path
from collect_preview_materials import normal
from godot_skeletal_export import reader
from godot_export import read_entry,require
from godot_map_events import extract

MAX_CLIP=8*1024*1024
MAX_TOTAL=24*1024*1024

def pairs(raw):
    """Bounded KeyValues subset retaining repeated wave keys."""
    if not raw or len(raw)>2*1024*1024:return []
    pattern=r'//[^\r\n]*|"(?:\\.|[^"\\])*"|[{}]|[^\s{}"]+'
    tokens=[]
    for m in re.finditer(pattern,raw.decode("utf-8-sig","replace")):
        v=m.group()
        if v.startswith("//"):continue
        tokens.append(v[1:-1] if v.startswith('"') else v)
        if len(tokens)>100000:return []
    i=0
    def parse(depth):
        nonlocal i
        if depth>16:raise ValueError("KV depth")
        out=[]
        while i<len(tokens):
            k=tokens[i];i+=1
            if k=="}":return out
            if k=="{" or i>=len(tokens):raise ValueError("KV pair")
            v=tokens[i];i+=1
            out.append((k,parse(depth+1) if v=="{" else v))
        if depth:raise ValueError("KV block")
        return out
    try:return parse(0)
    except ValueError:return []

def waves(tree):
    for k,v in tree:
        if isinstance(v,list):
            if k.lower()=="rndwave":yield from waves(v)
        elif k.lower()=="wave":yield v

def sound_path(value):
    name=normal(value.lstrip("*#@><^)}$!?").replace("\\","/"))
    if not name:return None
    if not name.startswith("sound/"):name="sound/"+name
    return name if name.endswith(".wav") else None

def aliases(read):
    result={}
    manifest=pairs(read("scripts/game_sounds_manifest.txt"))
    for k,items in manifest:
        if not isinstance(items,list):continue
        for key,path in items[:128]:
            if not isinstance(path,str):continue
            path=normal(path)
            if not path or not path.startswith("scripts/") or not path.endswith(".txt"):continue
            for alias,tree in pairs(read(path)):
                if isinstance(tree,list):
                    names=list(dict.fromkeys(p for v in waves(tree) if (p:=sound_path(v))))
                    if names:result.setdefault(alias.lower(),names[:4])
    return result

def valid_wave(raw):
    if not raw or not 44<=len(raw)<=MAX_CLIP:return False
    try:
        with wave.open(io.BytesIO(raw),"rb") as f:
            n=f.getnframes();r=f.getframerate();c=f.getnchannels();w=f.getsampwidth()
            return 8000<=r<=48000 and c in (1,2) and w in (1,2) and 0<n<=r*90 and len(f.readframes(n))==n*c*w
    except (wave.Error,EOFError,ValueError):return False

def collect(environment,read):
    lookup=aliases(read)
    rows=[];unresolved=[];blobs={};total=0
    for e in environment[:256]:
        if e["cls"]!="asw_ambient_generic":continue
        keys={k.lower():v for k,v in e["keys"].items()}
        message=keys.get("message","")
        names=lookup.get(message.lower(),[]) or ([sound_path(message)] if sound_path(message) else [])
        files=[]
        for name in names:
            raw=read(name)
            if not valid_wave(raw):continue
            digest=hashlib.sha256(raw).hexdigest()
            filename="ambient_"+digest[:24]+".wav"
            if filename not in blobs:
                if total+len(raw)>MAX_TOTAL:continue
                blobs[filename]=raw;total+=len(raw)
            files.append(filename)
        if files:
            rows.append({"id":e["id"],"position":e["position"],"files":files,"keys":keys,"message":message})
        else:unresolved.append({"id":e["id"],"message":message})
    return rows,blobs,unresolved

def stage_ambient(apk,destination,game=None):
    destination=Path(destination)
    info=json.loads((destination/"map_info.json").read_text(encoding="utf-8"))
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    report=extract(data,extended=True)
    require(report["map_sha256"]==info["map_sha256"],"project map mismatch")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    rows,blobs,missing=collect(report["environment"],reader(game,audio=True))
    target=destination/"ambient_audio";target.mkdir(exist_ok=True)
    for name,raw in blobs.items():
        p=target/name
        if p.exists():require(p.read_bytes()==raw,"ambient resource mismatch")
        else:
            with p.open("xb") as stream:stream.write(raw)
    output=destination/"ambient_audio.json"
    layout={"map_sha256":report["map_sha256"],"emitters":rows}
    # Normalize tuples for stable equality across runs.
    layout=json.loads(json.dumps(layout))
    if output.exists():require(json.loads(output.read_text(encoding="utf-8"))==layout,"existing ambient layout differs")
    else:
        with output.open("x",encoding="utf-8") as stream:json.dump(layout,stream,ensure_ascii=True)
    return {"emitters":len(rows),"files":len(blobs),"bytes":sum(map(len,blobs.values())),"unresolved":missing}
