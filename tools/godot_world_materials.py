"""Private original world materials and higher resolution texture staging."""
import hashlib
import io
import json
import math
import os
import struct
import zipfile
import zlib
from pathlib import Path
from godot_export import require,read_entry,lump
from godot_skeletal_export import reader
from godot_ambient_audio import pairs
from collect_preview_materials import material_path,normal
from vtf_tiles import decode_tile

TILE=256
MAX_FILES=128

def resolve(name,read,chain=()):
    path=material_path(name,".vmt")
    if not path or path in chain or len(chain)>=8:return None
    tree=pairs(read(path))
    if not tree or not isinstance(tree[0][1],list):return None
    shader,body=tree[0]
    fields={k.lower():v for k,v in body if isinstance(v,str)}
    if shader.lower()=="patch":
        base=resolve(fields.get("include",""),read,chain+(path,))
        if base is None:return None
        shader,fields=base[0],dict(base[1])
        for key,values in body:
            if not isinstance(values,list):continue
            for k,v in values:
                if isinstance(v,str) and (key.lower()=="replace" or (key.lower()=="insert" and k.lower() not in fields)):
                    fields[k.lower()]=v
    return shader.lower(),fields

def number(value,default,lo,hi):
    try:
        x=float(value)
        return max(lo,min(hi,x)) if math.isfinite(x) else default
    except (ValueError,TypeError):return default

def flag(fields,key):
    return number(fields.get(key),0,0,1)>0

def rgba_png(raw):
    require(len(raw)==TILE*TILE*4,"world texture length")
    def chunk(tag,data):
        return struct.pack(">I",len(data))+tag+data+struct.pack(">I",zlib.crc32(tag+data)&0xffffffff)
    rows=b"".join(b"\0"+raw[i:i+TILE*4] for i in range(0,len(raw),TILE*4))
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">2I5B",TILE,TILE,8,6,0,0,0))+chunk(b"IDAT",zlib.compress(rows))+chunk(b"IEND",b"")

def glb_materials(path):
    raw=path.read_bytes()
    require(20<=len(raw)<=64*1024*1024 and raw[:4]==b"glTF","world glb")
    size,kind=struct.unpack_from("<I4s",raw,12)
    require(kind==b"JSON" and 20+size<=len(raw),"world glb json")
    doc=json.loads(raw[20:20+size])
    require(len(doc["meshes"])==1,"world mesh count")
    return [doc["materials"][p["material"]]["name"] for p in doc["meshes"][0]["primitives"]]

def collect(names,read):
    rows=[];images={};unresolved=[]
    for name in names:
        row={"name":name}
        result=resolve(name,read)
        if result is None:
            unresolved.append(name);rows.append(row);continue
        shader,fields=result
        row.update(shader=shader,cutout=flag(fields,"$alphatest"),translucent=flag(fields,"$translucent"),
                   additive=flag(fields,"$additive"),emissive=flag(fields,"$selfillum"),
                   cutoff=number(fields.get("$alphatestreference"),.5,0,1),
                   opacity=number(fields.get("$alpha"),1,0,1),
                   detail_scale=number(fields.get("$detailscale"),4,.1,32),
                   detail_factor=number(fields.get("$detailblendfactor"),1,0,1),
                   detail_mode=number(fields.get("$detailblendmode"),0,0,20))
        for key,field in (("base","$basetexture"),("detail","$detail")):
            if key=="detail" and row["detail_mode"]!=0:continue
            path=material_path(fields.get(field,""),".vtf")
            if not path:continue
            filename=hashlib.sha256(path.encode()).hexdigest()[:24]+".png"
            if filename not in images:
                if len(images)>=MAX_FILES:continue
                raw=read(path)
                if not raw:continue
                try:images[filename]=rgba_png(decode_tile(raw,TILE,preserve_alpha=True))
                except (ValueError,struct.error):continue
            row[key]=filename
        rows.append(row)
    return rows,images,unresolved

def stage_world_materials(apk,destination,game=None):
    destination=Path(destination)
    info=json.loads((destination/"map_info.json").read_text(encoding="utf-8"))
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    require(digest==info["map_sha256"],"project map mismatch")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    local=reader(game)
    pak=bytes(lump(data,40,1))
    embedded={}
    if pak:
        with zipfile.ZipFile(io.BytesIO(pak)) as z:
            for entry in z.infolist()[:8192]:
                path=normal(entry.filename)
                if path and path.startswith("materials/") and path.endswith((".vmt",".vtf")) and entry.file_size<=8*1024*1024:
                    embedded[path]=z.read(entry)
    def read(path):return embedded.get(path) or local(path)
    names=glb_materials(destination/"lit_world.glb")
    rows,images,missing=collect(names,read)
    folder=destination/"world_materials";folder.mkdir(exist_ok=True)
    for name,raw in images.items():
        p=folder/name
        if p.exists():require(p.read_bytes()==raw,"existing texture differs")
        else:
            with p.open("xb") as f:f.write(raw)
    output=destination/"world_materials.json"
    layout={"map_sha256":digest,"surface_count":len(names),"surfaces":rows}
    if output.exists():require(json.loads(output.read_text(encoding="utf-8"))==layout,"existing material metadata differs")
    else:
        with output.open("x",encoding="utf-8") as f:json.dump(layout,f,ensure_ascii=True)
    return {"surfaces":len(names),"resolved":len(names)-len(missing),"base":sum("base" in r for r in rows),"detail":sum("detail" in r for r in rows),"cutout":sum(r.get("cutout",False) for r in rows),"translucent":sum(r.get("translucent",False) for r in rows),"additive":sum(r.get("additive",False) for r in rows),"emissive":sum(r.get("emissive",False) for r in rows),"files":len(images),"bytes":sum(map(len,images.values())),"missing":missing}
