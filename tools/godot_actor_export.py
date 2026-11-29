"""Convert validated APA2 vertex samples to textured GLB morph animation.
PC prototype: baked vertex morphs, not a skeletal or mobile-optimized export.
Private local assets only.
"""
import hashlib
import math
import struct
from array import array
from collections import defaultdict
import sys

def normal(a,b,c):
    u=[b[k]-a[k] for k in range(3)]
    v=[c[k]-a[k] for k in range(3)]
    n=(u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0])
    length=math.sqrt(sum(x*x for x in n))
    return tuple(x/length for x in n) if length>1e-10 else None

def scalar(g,values,bounds=False):
    data=array("f",values)
    if sys.byteorder!="little":data.byteswap()
    a={"bufferView":g.view(data.tobytes()),"componentType":5126,"count":len(data),"type":"SCALAR"}
    if bounds:a.update(min=[min(data)],max=[max(data)])
    return g.add("accessors",a)

def actor_glb(raw, mapdata, tile, name):
    from godot_export import Glb, require, xyz
    require(54 <= len(raw) <= 10*1024*1024, "APA size")
    magic,n,frames,fps,digest,materials,label_len = struct.unpack_from("<4sIIf32sIH",raw)
    require(magic==b"APA2" and digest==hashlib.sha256(mapdata).digest(), "APA2 map validation")
    require(1<=n<=20000 and 2<=frames<=24 and math.isfinite(fps) and .1<=fps<=120 and materials<=256 and label_len<=512, "APA2 bounds")
    p=54
    require(p+label_len<=len(raw),"APA label")
    clip=raw[p:p+label_len].decode("utf-8","replace");p+=label_len
    names=[""]
    for _ in range(materials):
        length=struct.unpack_from("<H",raw,p)[0];p+=2
        require(1<=length<=1024 and p+length<=len(raw),"APA material")
        names.append(raw[p:p+length].decode("utf-8","replace"));p+=length
    stride=n*36
    require(len(raw)==p+(frames+2)*stride,"APA length")
    base=p+(frames+1)*stride
    for (value,) in struct.iter_unpack("<f",memoryview(raw)[p+stride:]):
        require(math.isfinite(value) and abs(value)<=100000,"APA vertex")
    groups=defaultdict(list)
    for j in range(0,n*3,3):
        rows=[];slots=[]
        for k in range(j,j+3):
            u,v,slot=struct.unpack_from("<3f",raw,p+k*12)
            require(math.isfinite(u) and math.isfinite(v) and math.isfinite(slot) and slot==int(slot) and 0<=slot<len(names),"APA UV")
            pt=xyz(struct.unpack_from("<3f",raw,base+k*12))
            rows.append((pt,u,v));slots.append(int(slot))
        require(len(set(slots))==1,"APA mixed triangle material")
        norm=normal(*(row[0] for row in rows))
        if norm is not None:groups[names[slots[0]]].append((j,rows,norm))
    g=Glb(tile)
    primitives=[];kept=0
    for material,tris in groups.items():
        pos=[];uv=[];normals=[]
        for _,rows,norm in tris:
            for pt,u,v in rows:
                pos.extend(pt);uv.extend((u,v));normals.extend(norm)
        targets=[]
        for f in range(frames):
            offset=p+(f+1)*stride
            delta=[];ndelta=[]
            for j,rows,norm in tris:
                points=[xyz(struct.unpack_from("<3f",raw,offset+k*12)) for k in range(j,j+3)]
                newnorm=normal(*points) or norm
                for pt,row in zip(points,rows):
                    delta.extend(pt[k]-row[0][k] for k in range(3))
                    ndelta.extend(newnorm[k]-norm[k] for k in range(3))
            targets.append({"POSITION":g.accessor(delta,3,True),"NORMAL":g.accessor(ndelta,3)})
        primitives.append({"attributes":{"POSITION":g.accessor(pos,3,True),"NORMAL":g.accessor(normals,3),"TEXCOORD_0":g.accessor(uv,2)},"material":g.material(material),"targets":targets})
        kept+=len(tris)
    require(primitives,"empty actor")
    mesh=g.add("meshes",{"name":name,"primitives":primitives,"weights":[0.0]*frames,"extras":{"targetNames":["run_%02d"%i for i in range(frames)]}})
    g.node(name,mesh)
    g.doc["animations"]=[]
    times=[i/fps for i in range(frames+1)]
    weights=[float(j==i%frames) for i in range(frames+1) for j in range(frames)]
    for label,ts,ws in (("run",times,weights),("idle",[0.,1.],[0.]*(2*frames))):
        g.add("animations",{"name":label,"samplers":[{"input":scalar(g,ts,True),"output":scalar(g,ws),"interpolation":"LINEAR"}],"channels":[{"sampler":0,"target":{"node":0,"path":"weights"}}]})
    info={"name":name,"triangles_source":n,"triangles_exported":kept,"clip":clip,"run_samples":frames,"sample_fps":fps,"animation_exported":True,"textured_materials":len(g.doc["images"])}
    return g.bytes(),info

def stage_actors(apk,destination):
    """Add only missing actor GLBs to an existing matching private project."""
    import json
    import zipfile
    from pathlib import Path
    from godot_export import read_entry,require
    destination=Path(destination)
    require((destination/"project.godot").is_file(),"existing Godot project required")
    info=json.loads((destination/"map_info.json").read_text(encoding="utf-8"))
    report=[]
    with zipfile.ZipFile(apk) as z:
        data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
        require(info["map_sha256"]==hashlib.sha256(data).hexdigest(),"project map mismatch")
        def tile(name):
            try:return read_entry(z,"assets/preview_materials/"+hashlib.sha256(name.encode()).hexdigest()+".rgba",64*64*4)
            except KeyError:return None
        for source,name in (("preview_marine.bin","marine"),("preview_actor.bin","drone")):
            output=destination/(name+".glb")
            if output.exists():
                report.append({"name":name,"status":"existing, preserved"})
                continue
            blob,actor=actor_glb(read_entry(z,"assets/"+source,10*1024*1024),data,tile,name)
            with output.open("xb") as stream:stream.write(blob)
            report.append(actor)
    return report

if __name__=="__main__":
    import argparse
    import json
    import os
    from pathlib import Path
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--personal-use",action="store_true",required=True)
    parser.parse_args()
    if os.environ.get("CI") or os.environ.get("GITHUB_ACTIONS"):parser.error("private assets not allowed in public CI")
    private=Path(__file__).resolve().parents[1]/".private-assets"
    print(json.dumps(stage_actors(private/"AlienPort-personal.apk",private/"godot-preview"),indent=2))
