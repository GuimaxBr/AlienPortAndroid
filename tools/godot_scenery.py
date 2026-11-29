"""Extract original scenery placements and source materials, privately."""
import hashlib,io,json,os,struct,zipfile
from pathlib import Path
from godot_export import read_entry,require,lump,xyz
from godot_map_audit import rows
from godot_skeletal_export import reader
from godot_world_materials import resolve,rgba_png
from collect_preview_materials import material_path,normal
from vtf_tiles import decode_tile

CLASSES={"env_sprite","move_rope","keyframe_rope","infodecal","asw_env_explosion","func_precipitation"}
def stage_scenery(apk,destination,game=None):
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
                if name and name.startswith("materials/") and name.endswith((".vmt",".vtf")) and e.file_size<=16*1024*1024:
                    embedded[name]=z.read(e)
    def read(p):return embedded.get(p) or local(p)
    entities=[];textures={};missing=[]
    folder=destination/"scenery_textures";folder.mkdir(exist_ok=True)
    def texture(name):
        if not name:return None
        if name in textures:return textures[name]["file"]
        result=resolve(name,read)
        path=material_path(result[1].get("$basetexture",""),".vtf") if result else material_path(name,".vtf")
        raw=read(path) if path else None
        if raw:
            try:
                image=rgba_png(decode_tile(raw,256,preserve_alpha=True,frame=0))
                filename=hashlib.sha256(path.encode()).hexdigest()[:24]+".png"
                p=folder/filename
                if p.exists():require(p.read_bytes()==image,"existing scenery texture differs")
                else:
                    with p.open("xb") as f:f.write(image)
                textures[name]={"file":filename,"source":path,"shader":result[0] if result else "direct","fields":result[1] if result else {},"dimensions":list(struct.unpack_from("<2H",raw,16)),"frames":struct.unpack_from("<H",raw,24)[0]}
                return filename
            except (ValueError,struct.error):pass
        if name not in missing:missing.append(name)
        return None
    for i,(r,_) in enumerate(rows(data)):
        cls=r.get("classname")
        if cls not in CLASSES:continue
        keys={k.lower():v for k,v in r.items() if k.lower() not in ("classname","origin","targetname","hammerid")}
        origin=tuple(float(v) for v in r.get("origin","0 0 0").split())
        row={"id":i,"cls":cls,"name":r.get("targetname",""),"position":xyz(origin),"keys":keys}
        name=keys.get("model","") if cls=="env_sprite" else keys.get("ropematerial","") if cls in ("move_rope","keyframe_rope") else keys.get("texture","") if cls=="infodecal" else ""
        if name:row["material"]=name;row["texture"]=texture(name)
        entities.append(row)
    report=json.loads(json.dumps({"map_sha256":digest,"entities":entities,"textures":textures,"missing":missing}))
    p=destination/"scenery_layout.json";blob=json.dumps(report,separators=(",",":")).encode()
    if p.exists():require(p.read_bytes()==blob,"existing scenery layout differs")
    else:
        with p.open("xb") as f:f.write(blob)
    return {"entities":len(entities),"textures":len(textures),"missing":missing}
