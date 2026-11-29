"""Prepare a small private mesh animation from original local assets.

For the diagnostic preview only: CPU-baked vertex samples, not Source gameplay.
"""
from array import array
import math
import struct
import hashlib
import sys
from collect_preview_models import mdl_triangles
from studio_animation import skeleton,clips,sample,global_pose,rotate,multiply

def skin_vertex(point,weights,bones,pose):
    total=sum(w for _,w in weights)
    if not .95<=total<=1.05 or any(i>=len(bones) or i<0 or not math.isfinite(w) or w<0 for i,w in weights):
        raise ValueError("invalid skin weights")
    xyz=[0.,0.,0.]
    for i,w in weights:
        m=bones[i]["inverse_bind"]
        local=tuple(sum(m[a*4+k]*point[k] for k in range(3))+m[a*4+3] for a in range(3))
        pos,q=pose[i]
        r=rotate(q,local)
        for a in range(3):xyz[a]+=(pos[a]+r[a])*w/total
    if not all(math.isfinite(x) and abs(x)<100000 for x in xyz):raise ValueError("skinned vertex bounds")
    return xyz

def retarget_map(target,source):
    lookup={b["name"].lower():i for i,b in enumerate(source)}
    def parent_name(bones,b):
        return bones[b["parent"]]["name"].lower() if b["parent"]>=0 else ""
    result=[]
    for bone in target:
        i=lookup.get(bone["name"].lower(),-1)
        if i>=0 and parent_name(target,bone)!=parent_name(source,source[i]):i=-1
        result.append(i)
    return result

def retarget_pose(target,source,mapping,pose):
    result=[]
    for b,i in zip(target,mapping):
        if i<0:
            result.append((b["pos"],b["quat"]));continue
        original=source[i];p,q=pose[i]
        ox,oy,oz,ow=original["quat"]
        delta=multiply((-ox,-oy,-oz,ow),q)
        position=tuple(b["pos"][a]+p[a]-original["pos"][a] for a in range(3))
        result.append((position,multiply(b["quat"],delta)))
    return result

def included_pose(target,mapping,pose):
    # An included animation already expresses matched bones in the intended
    # local coordinate system. Applying another bind rotation rotates the root.
    return [pose[i] if i>=0 else (b["pos"],b["quat"]) for b,i in zip(target,mapping)]

def stage_actor(mapdata,dest,read,resolve_material,root="models/aliens/drone/drone",anim_root=None,filename="preview_actor.bin"):
    mdl,vvd=read(root+".mdl"),read(root+".vvd")
    vtx=read(root+".dx90.vtx") or read(root+".vtx")
    if not (mdl and vvd and vtx):return {"available":False,"reason":"missing original actor files"}
    try:
        bones=skeleton(mdl)
        mesh=None;attempts=[]
        for lod in (2,1,0):
            try:
                mesh=mdl_triangles(mdl,vvd,vtx,lod_level=lod,textured=True,weighted=True)
                attempts.append((lod,len(mesh)//3))
                if len(mesh)//3<=20000:break
                mesh=None
            except ValueError as exc:attempts.append((lod,str(exc)))
        if not mesh:raise ValueError("actor mesh budget/layout: "+str(attempts))
        # Confirm inverse-bind matrix convention against the unanimated mesh.
        bind=global_pose(bones,[(b["pos"],b["quat"]) for b in bones])
        worst=0.
        for point,_,_,weights in mesh:
            actual=skin_vertex(point,weights,bones,bind)
            worst=max(worst,math.dist(actual,point))
        if worst>2:raise ValueError("inverse bind mismatch")
        animation=read(anim_root+".mdl") if anim_root else mdl
        if not animation:raise ValueError("missing included animation model")
        anim_bones=skeleton(animation) if anim_root else bones
        mapping=retarget_map(bones,anim_bones) if anim_root else list(range(len(bones)))
        if anim_root and sum(i>=0 for i in mapping)<len(bones)*.65:raise ValueError("insufficient matched animation bones")
        animations=clips(animation)
        candidates=sorted(animations,key=lambda c:(c["name"].lower() not in ("a_runn","@run"),"run" not in c["name"].lower(),"walk" not in c["name"].lower(),"idle" not in c["name"].lower(),not bool(c["flags"]&1),-min(c["frames"],40)))
        selected=None
        for clip in candidates:
            if clip["frames"]<3 or clip["fps"]<=0 or not clip["flags"]&1:continue
            n=min(24,clip["frames"]-1,max(2,(8*1024*1024)//(12*len(mesh))-1))
            if n<2:continue
            try:
                local=[sample(animation,anim_bones,clip,k*(clip["frames"]-1)//n) for k in range(n)]
                frames=[global_pose(bones,included_pose(bones,mapping,pose) if anim_root else pose) for pose in local]
                selected=(clip,frames)
                break
            except (ValueError,struct.error):continue
        if selected is None:raise ValueError("no supported looping actor clip")
        clip,poses=selected
        idle_pose=None;idle_name=None
        for idle in sorted((a for a in animations if 'idle' in a['name'].lower() and not any(s in a['name'].lower() for s in ('jump','fall','land','death','dead','layer'))),key=lambda a:(a['name'].lower() not in ('a_idle','@idle','@idle01'),not bool(a['flags']&1))):
            try:
                local=sample(animation,anim_bones,idle,0)
                idle_pose=global_pose(bones,included_pose(bones,mapping,local) if anim_root else local)
                idle_name=idle['name'];break
            except (ValueError,struct.error):continue
        if idle_pose is None:idle_pose=bind;idle_name='bind fallback'
        mats={};resolved={};uvs=array("f")
        for point,uv,refs,weights in mesh:
            if refs not in resolved:resolved[refs]=resolve_material(refs)
            name=resolved[refs]
            if name and name not in mats:mats[name]=len(mats)+1
            uvs.extend((*uv,float(mats.get(name,0))))
        frames=array("f")
        for pose in poses:
            for point,uv,refs,weights in mesh:
                frames.extend(skin_vertex(point,weights,bones,pose))
        if idle_pose is not None:
            for point,uv,refs,weights in mesh:
                frames.extend(skin_vertex(point,weights,bones,idle_pose))
        if sys.byteorder!="little":uvs.byteswap();frames.byteswap()
        fps=len(poses)*clip["fps"]/(clip["frames"]-1)
        if not .1<=fps<=120:raise ValueError("preview frame rate")
        label=clip["name"].encode("utf-8")[:512]
        with (dest/filename).open("wb") as f:
            f.write(struct.pack("<4sIIf32sIH",b"APA2" if idle_pose is not None else b"APA1",len(mesh)//3,len(poses),fps,hashlib.sha256(mapdata).digest(),len(mats),len(label)))
            f.write(label)
            for name in mats:
                raw=name.encode("utf-8");f.write(struct.pack("<H",len(raw)));f.write(raw)
            uvs.tofile(f);frames.tofile(f)
        return {"available":True,"model":root,"clip":clip["name"],"bones":len(bones),"triangles":len(mesh)//3,
                "idle_pose":idle_name,"matched_bones":sum(i>=0 for i in mapping),"frames":len(poses),"sample_fps":round(fps,2),"bind_error":round(worst,4)}
    except (ValueError,struct.error,IndexError) as exc:
        return {"available":False,"reason":str(exc)}
