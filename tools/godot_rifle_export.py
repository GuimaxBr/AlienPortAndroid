"""Private original assault rifle mesh export (rest pose; no bonemerge)."""
import os
import math
import re
import struct
from pathlib import Path
from collections import defaultdict
from collect_preview_materials import parse_vpk,safe_file,normal,material_path,BASE,INCLUDE,LIMIT
from collect_preview_models import mdl_triangles
from godot_export import Glb,xyz,require
from vtf_tiles import decode_tile

def build_rifle(game,hand_local=False):
    roots=[p for p in (game/"reactivedrop",game/"swarm") if p.is_dir()]
    require(roots,"local game not found")
    index={}
    for root in roots:
        for path in sorted(root.glob("*_dir.vpk"))[:32]:
            if safe_file(game,path):
                for key,entry in parse_vpk(path).items():index.setdefault(key,entry)
    def read(name):
        if not name or normal(name)!=name:return None
        for root in roots:
            p=safe_file(root,root/name)
            if p and p.stat().st_size<=LIMIT:return p.read_bytes()
        if name in index:
            path,off,length,preload=index[name]
            p=safe_file(game,path)
            if p and 0<=off and off+length<=p.stat().st_size:
                with p.open("rb") as f:
                    f.seek(off);return preload+f.read(length)
        return None
    def texture(name,visited):
        if not name or name in visited or len(visited)>=8:return None
        visited.add(name)
        raw=read(name)
        if raw is None or len(raw)>65536:return None
        text=re.sub(r"//[^\r\n]*","",raw.decode("utf-8","replace"))
        m=BASE.search(text)
        if m:
            raw=read(material_path(m.group(1),".vtf"))
            if raw:
                try:return decode_tile(raw)
                except (ValueError,struct.error):return None
        m=INCLUDE.search(text)
        return texture(material_path(m.group(1),".vmt"),visited) if m else None
    base="models/weapons/assaultrifle/assaultrifle"
    mdl,vvd=read(base+".mdl"),read(base+".vvd")
    vtx=read(base+".vtx") or read(base+".dx90.vtx")
    require(mdl and vvd and vtx,"rifle dependencies missing")
    rows=mdl_triangles(mdl,vvd,vtx,lod_level=2,textured=True)
    require(0<len(rows)<=30000,"rifle triangle limit")
    from studio_animation import skeleton,attachments,global_pose,rotate
    bones=skeleton(mdl)
    muzzle=attachments(mdl,bones)["muzzle"]
    bind=global_pose(bones,[(b["pos"],b["quat"]) for b in bones])
    pos,quat=bind[muzzle["bone"]]
    m=muzzle["matrix"]
    local=rotate(quat,(m[3],m[7],m[11]))
    muzzle_point=xyz(tuple(pos[k]+local[k] for k in range(3)))
    # Position is authored; grip is provisional. Use the muzzle-facing horizontal axis.
    forward=rotate(quat,(m[0],m[4],m[8]))
    fx,fz=forward[0],-forward[1]
    norm=math.hypot(fx,fz)
    require(norm>.1,"rifle muzzle direction")
    fx,fz=fx/norm,fz/norm
    def aligned(p):
        x,y,z=xyz(p)
        x-=muzzle_point[0];y-=muzzle_point[1];z-=muzzle_point[2]
        return (fz*-x+fx*z,y,-fx*x-fz*z-.5)
    hand_name=None
    mount_muzzle=None
    mount_forward=None
    if hand_local:
        marine=read("models/swarm/marine/marine.mdl")
        require(marine,"marine missing")
        marine_bones=skeleton(marine)
        match=[i for i,b in enumerate(bones) if b["name"].lower()=="valvebiped.bip01_r_hand"]
        require(len(match)==1 and bones[match[0]]["parent"]==-1,"weapon hand root mismatch")
        hand_index=match[0]
        marine_match=[b["name"] for b in marine_bones if b["name"].lower()==bones[hand_index]["name"].lower()]
        require(len(marine_match)==1,"marine hand bone mismatch")
        hand_name=marine_match[0]
        hp,hq=bind[hand_index]
        inverse=(-hq[0],-hq[1],-hq[2],hq[3])
        def aligned(p):
            return xyz(rotate(inverse,tuple(p[k]-hp[k] for k in range(3))))
        # Preserve the actual weapon-root coordinates and authored muzzle attachment.
        source_muzzle=tuple(pos[k]+local[k] for k in range(3))
        mount_muzzle=aligned(source_muzzle)
        v=rotate(inverse,forward)
        mount_forward=(v[0],v[2],-v[1])
        require(.8<math.sqrt(sum(v*v for v in mount_forward))<1.2,"muzzle forward")
        require(.2<math.sqrt(sum(v*v for v in mount_muzzle))<1.5,"muzzle hand distance")
        # Roundtrip the coordinate transform independently for each mesh vertex.
        error=0.
        for p,_,_ in rows:
            q=aligned(p);raw=(q[0]/.0254,-q[2]/.0254,q[1]/.0254)
            restored=rotate(hq,raw)
            error=max(error,math.dist(p,tuple(hp[k]+restored[k] for k in range(3))))
        require(error<.001,"hand-local roundtrip")
    cache={};tiles={};groups=defaultdict(list)
    for p,uv,candidates in rows:
        if candidates not in cache:
            chosen=""
            for c in candidates:
                raw=texture(material_path(c,".vmt"),set())
                if raw:
                    chosen=c;tiles[c]=raw;break
            cache[candidates]=chosen
        groups[cache[candidates]].append((aligned(p),*uv))
    glb=Glb(tiles.get)
    glb.node("rifle",glb.mesh(groups,"rifle"))
    bounds=[[min(aligned(r[0])[k] for r in rows) for k in range(3)],[max(aligned(r[0])[k] for r in rows) for k in range(3)]]
    report={"triangles":len(rows)//3,"textured_materials":len(tiles),"bounds_m":bounds,"muzzle_local_m":[0,0,-.5],"authored_muzzle_m":muzzle_point,"grip_approximate":True}
    if hand_local:
        # Markers are part of the GLB; no sidecar required or overwriting the older rifle.
        for name,point in (("MuzzleSocket",mount_muzzle),("MuzzleForward",tuple(mount_muzzle[k]+mount_forward[k]*.1 for k in range(3)))):
            glb.doc["scenes"][0]["nodes"].append(glb.add("nodes",{"name":name,"translation":point}))
        report.update(hand_bone=hand_name,muzzle_local_m=mount_muzzle,muzzle_forward=mount_forward,grip_approximate=False,rigid_mount=True,roundtrip_error=error)
    return glb.bytes(),report

def stage_rifle(destination,game=None):
    destination=Path(destination)
    require((destination/"project.godot").is_file(),"existing Godot project required")
    output=destination/"rifle.glb"
    if output.exists():return {"status":"existing, preserved"}
    if game is None:
        game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    blob,report=build_rifle(game)
    with output.open("xb") as f:f.write(blob)
    return report

def stage_hand_rifle(destination,game=None):
    destination=Path(destination)
    require((destination/"project.godot").is_file(),"existing Godot project required")
    output=destination/"rifle_hand.glb"
    if output.exists():return {"status":"existing, preserved"}
    if game is None:
        game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    blob,report=build_rifle(game,hand_local=True)
    with output.open("xb") as f:f.write(blob)
    return report
