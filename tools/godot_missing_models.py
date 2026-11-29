"""Recover authored model-bearing entities omitted by the preview allowlist.
Private assets only. Corpse poses are baked from a named local clip when available;
no arbitrary death pose is substituted for missing authoring data.
"""
import os,json,hashlib,math,zipfile,struct
from pathlib import Path
from collections import defaultdict
from godot_export import Glb,xyz,pose_matrix,require,read_entry
from godot_map_audit import rows
from godot_skeletal_export import reader
from collect_preview_materials import normal,material_path
from collect_preview_models import mdl_triangles
from godot_world_materials import resolve
from vtf_tiles import decode_tile
from studio_animation import skeleton,clips,sample,global_pose
from collect_actor_preview import skin_vertex

CLASSES={"asw_client_corpse","asw_remote_turret"}
# Authoritative model names from ReactiveDrop/reactivedrop_public_src:
# src/game/server/swarm/asw_pickup_equipment.cpp, asw_pickup_weapon.cpp,
# asw_ammo_drop.cpp (reactivedrop_beta).
PICKUP_MODELS={
    "asw_pickup_fire_extinguisher":"models/swarm/fireext/fireextpickup.mdl",
    "asw_pickup_medkit":"models/items/personalmedkit/personalmedkit.mdl",
    "asw_pickup_pdw":"models/weapons/pdw/pdw.mdl",
    "asw_pickup_welder":"models/swarm/welder/welder.mdl",
    "asw_ammo_drop":"models/items/ammobag/ammobag.mdl",
}
def vector(s,n,default):
    try:
        p=tuple(float(v) for v in s.split())
        if len(p)==n and all(math.isfinite(v) and abs(v)<1e7 for v in p):return p
    except (ValueError,AttributeError):pass
    return default

def integer(s,default=0):
    try:return max(0,min(65535,int(s)))
    except (ValueError,TypeError):return default

def build(data,read,pickups=False):
    tiles={};resolved={};mesh_cache={};g=Glb(tiles.get);records=[];missing=[]
    def choose(refs):
        if refs in resolved:return resolved[refs]
        chosen=""
        for ref in refs:
            name=normal(ref)
            if not name:continue
            material=resolve(name,read)
            if material:
                texture=material_path(material[1].get("$basetexture",""),".vtf")
                raw=read(texture) if texture else None
                if raw:
                    try:tiles[name]=decode_tile(raw);chosen=name;break
                    except (ValueError,struct.error):pass
        resolved[refs]=chosen
        return chosen
    for eid,(fields,_) in enumerate(rows(data)):
        cls=fields.get("classname")
        if cls not in (PICKUP_MODELS if pickups else CLASSES):continue
        name=normal(PICKUP_MODELS[cls] if pickups else fields.get("model",""))
        key_fields={k:v for k,v in fields.items() if k.lower() not in ("classname","origin","angles","model","hammerid","targetname")}
        try:
            require(name and name.startswith("models/") and name.endswith(".mdl"),"invalid model")
            origin=vector(fields.get("origin"),3,None)
            require(origin is not None,"missing origin")
            angles=vector(fields.get("angles"),3,(0,0,0))
            skin=integer(fields.get("skin"));body=integer(fields.get("body"))
            sequence=fields.get("ragdollsequence",fields.get("sequence",fields.get("Sequence","")))
            frame=fields.get("cycle",fields.get("Cycle",""))
            key=(name,skin,body,sequence,frame)
            if key not in mesh_cache:
                root=name[:-4]
                mdl,vvd=read(name),read(root+".vvd")
                vtx=read(root+".dx90.vtx") or read(root+".vtx") or read(root+".sw.vtx")
                require(mdl and vvd and vtx,"model companions missing")
                model_rows=mdl_triangles(mdl,vvd,vtx,lod_level=2,textured=True,skin=skin,bodygroup=body,weighted=cls=="asw_client_corpse")
                require(0<len(model_rows)<=65536*3,"model budget")
                mode="bind"
                posed=None;bones=None
                if cls=="asw_client_corpse" and sequence:
                    bones=skeleton(mdl)
                    selected=next((c for c in clips(mdl) if c["name"].lower()==sequence.lower()),None)
                    if selected:
                        try:cycle=max(0,min(1,float(frame or 1)))
                        except ValueError:cycle=1
                        posed=global_pose(bones,sample(mdl,bones,selected,round(cycle*(selected["frames"]-1))))
                        mode="authored_local_clip"
                groups=defaultdict(list)
                for row in model_rows:
                    p,uv,refs=row[:3]
                    if posed is not None:p=skin_vertex(p,row[3],bones,posed)
                    groups[choose(refs)].append((xyz(p),*uv))
                mesh=g.mesh(groups,"extra_mesh_"+str(len(mesh_cache)))
                mesh_cache[key]=(mesh,mode,len(model_rows)//3,len(groups)-int("" in groups),"" in groups)
            mesh,mode,count,textured,untextured=mesh_cache[key]
            g.node("extra_"+str(eid),mesh,pose_matrix((*origin,*angles)),eid)
            records.append({"id":eid,"cls":cls,"name":fields.get("targetname",""),"model":name,"position":xyz(origin),"angles":angles,"skin":skin,"body":body,"pose":mode,"triangles":count,"textured_materials":textured,"untextured":untextured,"keys":key_fields})
        except (ValueError,struct.error,IndexError) as e:
            missing.append({"id":eid,"cls":cls,"model":name,"keys":key_fields,"reason":str(e)})
    require(records,"no recovered entities")
    return g.bytes(),records,missing

def stage_missing_models(apk,destination,game=None,pickups=False):
    destination=Path(destination)
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    require(json.loads((destination/"map_info.json").read_text())["map_sha256"]==digest,"map mismatch")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    blob,records,missing=build(data,reader(game),pickups=pickups)
    report=json.loads(json.dumps({"map_sha256":digest,"entities":records,"missing":missing,"glb_sha256":hashlib.sha256(blob).hexdigest()}))
    stem="original_pickups" if pickups else "extra_models"
    for filename,raw in ((stem+".glb",blob),(stem+".json",json.dumps(report,separators=(",",":")).encode())):
        p=destination/filename
        if p.exists():require(p.read_bytes()==raw,"existing extra model resource differs")
        else:
            with p.open("xb") as f:f.write(raw)
    return report

def stage_pickups(apk,destination,game=None):
    return stage_missing_models(apk,destination,game,pickups=True)
