"""Private rigid hand-local equipment preview. Preserve source meshes/textures."""
import os,json,hashlib,math,struct
from pathlib import Path
from collections import defaultdict
from godot_export import Glb,xyz,require
from godot_skeletal_export import reader
from godot_missing_models import PICKUP_MODELS
from godot_world_materials import resolve
from collect_preview_materials import material_path
from collect_preview_models import mdl_triangles
from studio_animation import skeleton,attachments,global_pose,rotate
from vtf_tiles import decode_tile

MODELS={"pdw":PICKUP_MODELS["asw_pickup_pdw"],"extinguisher":PICKUP_MODELS["asw_pickup_fire_extinguisher"],"welder":PICKUP_MODELS["asw_pickup_welder"]}
def build(name,read,side=None):
    path=MODELS[name];base=path[:-4]
    mdl,vvd=read(path),read(base+".vvd")
    vtx=read(base+".dx90.vtx") or read(base+".vtx")
    require(mdl and vvd and vtx,"equipment companions")
    rows=mdl_triangles(mdl,vvd,vtx,lod_level=2,textured=True,weighted=side is not None)
    require(0<len(rows)<=90000,"equipment geometry budget")
    bones=skeleton(mdl);bind=global_pose(bones,[(b["pos"],b["quat"]) for b in bones])
    sockets=attachments(mdl,bones)
    hand=next((i for i,b in enumerate(bones) if b["name"].lower()=="valvebiped.bip01_"+("l" if side=="left" else "r")+"_hand"),None)
    mixed=0
    if side is not None:
        require(name=="pdw" and hand is not None,"dual hand unavailable")
        roots={i:("left" if b["name"].lower().endswith("_l_hand") else "right") for i,b in enumerate(bones) if b["name"].lower() in ("valvebiped.bip01_r_hand","valvebiped.bip01_l_hand")}
        require(len(roots)==2,"dual roots")
        def root(i):
            while i>=0:
                if i in roots:return roots[i]
                i=bones[i]["parent"]
            raise ValueError("unmapped PDW bone")
        selected=[]
        for j in range(0,len(rows),3):
            scores=defaultdict(float)
            for v in rows[j:j+3]:
                for i,weight in v[3]:
                    if weight>0:scores[root(i)]+=weight
            require(scores,"unweighted PDW face")
            if len(scores)>1:mixed+=1
            if max(scores,key=scores.get)==side:selected.extend(v[:3] for v in rows[j:j+3])
        rows=selected
        require(rows,"empty PDW hand")
    # If a pickup has no hand bone, preserve original orientation and center grip.
    # This is deliberately reported as approximate, not original bonemerge.
    if hand is not None:
        hp,hq=bind[hand];inv=(-hq[0],-hq[1],-hq[2],hq[3])
        def align(p):return xyz(rotate(inv,tuple(p[k]-hp[k] for k in range(3))))
        def direction(v):
            x,y,z=rotate(inv,v);return (x,z,-y)
    else:
        center=tuple((min(r[0][i] for r in rows)+max(r[0][i] for r in rows))*.5 for i in range(3))
        def align(p):return xyz(tuple(p[k]-center[k] for k in range(3)))
        def direction(v):return (v[0],v[2],-v[1])
    names=[k for k in sockets if "muzzle" in k.lower()]
    if side is not None:
        names=["muzzle_flash_l" if side=="left" else "muzzle"]
        require(names[0] in sockets,"missing dual muzzle")
    muzzle=None;forward=None
    if names:
        a=sockets[names[0]];pos,q=bind[a["bone"]];m=a["matrix"]
        offset=rotate(q,(m[3],m[7],m[11]))
        muzzle=align(tuple(pos[k]+offset[k] for k in range(3)))
        forward=direction(rotate(q,(m[0],m[4],m[8])))
    if muzzle is None:
        muzzle=(.25,0,0);forward=(1,0,0)
    length=math.sqrt(sum(x*x for x in forward))
    require(.8<length<1.2,"equipment socket direction")
    tiles={};cache={};groups=defaultdict(list)
    for p,uv,refs in rows:
        if refs not in cache:
            chosen=""
            for ref in refs:
                mat=resolve(ref,read)
                if not mat:continue
                tex=material_path(mat[1].get("$basetexture",""),".vtf")
                raw=read(tex) if tex else None
                if raw:
                    try:tiles[ref]=decode_tile(raw);chosen=ref;break
                    except (ValueError,struct.error):pass
            cache[refs]=chosen
        groups[cache[refs]].append((align(p),*uv))
    require("" not in groups,"equipment texture missing")
    g=Glb(tiles.get);g.node(name,g.mesh(groups,name))
    for label,p in (("MuzzleSocket",muzzle),("MuzzleForward",tuple(muzzle[k]+forward[k]*.1 for k in range(3)))):
        g.doc["scenes"][0]["nodes"].append(g.add("nodes",{"name":label,"translation":p}))
    blob=g.bytes()
    return blob,{"name":name,**({"side":side,"mixed_triangles":mixed} if side is not None else {}),"triangles":len(rows)//3,"materials":len(tiles),"hand":bones[hand]["name"] if hand is not None else None,"bones":[b["name"] for b in bones],"attachments":list(sockets),"muzzle":muzzle,"grip_approximate":hand is None,"socket_approximate":not names,"rigid_mount":True,"sha256":hashlib.sha256(blob).hexdigest()}

def stage_equipment(destination,game=None):
    destination=Path(destination)
    require((destination/"project.godot").is_file(),"existing project")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    read=reader(game);report=[]
    for name in MODELS:
        blob,info=build(name,read)
        p=destination/(name+"_hand.glb")
        if p.exists():require(p.read_bytes()==blob,"existing equipment differs")
        else:
            with p.open("xb") as f:f.write(blob)
        report.append(info)
    p=destination/"equipment_hand.json"
    raw=json.dumps(report,separators=(",",":")).encode()
    if p.exists():require(p.read_bytes()==raw,"existing metadata differs")
    else:
        with p.open("xb") as f:f.write(raw)
    return report

def stage_dual_pdw(destination,game=None):
    destination=Path(destination)
    require((destination/"project.godot").is_file(),"existing project")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    read=reader(game);result=[]
    for side in ("right","left"):
        blob,info=build("pdw",read,side)
        p=destination/("pdw_"+side+"_hand.glb")
        if p.exists():require(p.read_bytes()==blob,"existing dual equipment differs")
        else:
            with p.open("xb") as f:f.write(blob)
        result.append(info)
    require(sum(x["triangles"] for x in result)==8508,"PDW triangle coverage")
    raw=json.dumps(result,separators=(",",":")).encode();p=destination/"pdw_dual.json"
    if p.exists():require(p.read_bytes()==raw,"existing dual metadata differs")
    else:
        with p.open("xb") as f:f.write(raw)
    return result
