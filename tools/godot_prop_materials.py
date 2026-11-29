"""Restore original VMT properties and aspect-correct textures for map props."""
import hashlib,io,json,os,struct,zipfile,zlib
from pathlib import Path
from godot_export import require,read_entry,lump
from godot_skeletal_export import reader
from godot_world_materials import resolve,flag,number
from collect_preview_materials import normal,material_path
from vtf_tiles import decode_tile

def png(w,h,raw):
    require(len(raw)==w*h*4,"image size")
    def chunk(tag,b):return struct.pack(">I",len(b))+tag+b+struct.pack(">I",zlib.crc32(tag+b)&0xffffffff)
    rows=b"".join(b"\0"+raw[i:i+w*4] for i in range(0,len(raw),w*4))
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">2I5B",w,h,8,6,0,0,0))+chunk(b"IDAT",zlib.compress(rows))+chunk(b"IEND",b"")

def stage_prop_materials(apk,destination,game=None):
    destination=Path(destination)
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    require(json.loads((destination/"map_info.json").read_text())["map_sha256"]==digest,"map mismatch")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    local=reader(game);embedded={}
    pak=bytes(lump(data,40,1))
    if pak:
        with zipfile.ZipFile(io.BytesIO(pak)) as z:
            for e in z.infolist()[:8192]:
                name=normal(e.filename)
                if name and name.startswith("materials/") and name.endswith((".vmt",".vtf")) and e.file_size<=16*1024*1024:embedded[name]=z.read(e)
    def read(p):return embedded.get(p) or local(p)
    raw=(destination/"map.glb").read_bytes();n=struct.unpack_from("<I",raw,12)[0]
    doc=json.loads(raw[20:20+n])
    indices={node["mesh"] for node in doc["nodes"] if node.get("name","").startswith(("prop_","entity_"))}
    names=sorted({doc["materials"][p["material"]]["name"] for i in indices for p in doc["meshes"][i]["primitives"]})
    mesh_layout={"map_sha256":digest,"nodes":{node["name"]:[doc["materials"][p["material"]]["name"] for p in doc["meshes"][node["mesh"]]["primitives"]] for node in doc["nodes"] if node.get("name","").startswith(("prop_","entity_"))}}
    path=destination/"prop_mesh_materials.json";blob=json.dumps(mesh_layout,separators=(",",":")).encode()
    if path.exists():require(path.read_bytes()==blob,"existing mesh material layout differs")
    else:
        with path.open("xb") as f:f.write(blob)
    # Previously staged textures have already been verified; avoid decoding
    # the entire set every time unrelated assets are added.
    path=destination/"prop_materials.json"
    if path.is_file():
        previous=json.loads(path.read_text())
        if previous.get("map_sha256")==digest and not previous.get("missing") and {r["name"] for r in previous["materials"]}==set(names) and all((destination/"prop_materials"/r["base"]["file"]).is_file() for r in previous["materials"]):
            return {"materials":len(names),"status":"existing, preserved"}
    folder=destination/"prop_materials";folder.mkdir(exist_ok=True)
    rows=[];images={};missing=[]
    def texture(path):
        if not path:return None
        if path in images:return images[path]
        data=read(path)
        if not data:return None
        try:w,h,rgba=decode_tile(data,512,preserve_alpha=True,frame=0,preserve_aspect=True)
        except (ValueError,struct.error):return None
        filename=hashlib.sha256(path.encode()).hexdigest()[:24]+".png"
        blob=png(w,h,rgba);p=folder/filename
        if p.exists():require(p.read_bytes()==blob,"existing prop texture differs")
        else:
            with p.open("xb") as f:f.write(blob)
        info={"file":filename,"size":[w,h],"source_size":list(struct.unpack_from("<2H",data,16)),"alpha_min":min(rgba[3::4]),"alpha_max":max(rgba[3::4])}
        images[path]=info;return info
    for name in names:
        mat=resolve(name,read)
        if mat is None:missing.append(name);continue
        shader,f=mat
        base=texture(material_path(f.get("$basetexture",""),".vtf"))
        if base is None:missing.append(name);continue
        rows.append({"name":name,"shader":shader,"base":base,"cutout":flag(f,"$alphatest"),"cutoff":number(f.get("$alphatestreference"),.5,0,1),"translucent":flag(f,"$translucent"),"additive":flag(f,"$additive"),"nocull":flag(f,"$nocull"),"emissive":flag(f,"$selfillum"),"phong":flag(f,"$phong"),"phong_exponent":number(f.get("$phongexponent"),16,1,128),"opacity":number(f.get("$alpha"),1,0,1),"fields":f})
    report={"map_sha256":digest,"materials":rows,"missing":missing,"texture_count":len(images),"pixels":sum(i["size"][0]*i["size"][1] for i in images.values())}
    p=destination/"prop_materials.json";blob=json.dumps(report,separators=(",",":")).encode()
    if p.exists():require(p.read_bytes()==blob,"existing prop metadata differs")
    else:
        with p.open("xb") as f:f.write(blob)
    return {"materials":len(rows),"missing":missing,"textures":len(images),"pixels":report["pixels"],"cutout":sum(r["cutout"] for r in rows),"translucent":sum(r["translucent"] for r in rows)}
