"""Read-only audit of the original BSP against the existing private Godot project.
No staging, regeneration or changes to assets. Counts are coverage, not visual parity.
"""
import collections
import hashlib
import json
import math
import re
import struct
import zipfile
import io
import os
from pathlib import Path
from godot_export import lump,read_entry,require,world,xyz,pose_matrix
from collect_preview_models import static_props,entity_props
from godot_map_events import extract

def histogram(items):
    return dict(sorted(collections.Counter(items).items()))

def document(path):
    raw=path.read_bytes()
    require(len(raw)>=20 and raw[:4]==b"glTF","GLB header")
    size,tag=struct.unpack_from("<I4s",raw,12)
    require(tag==b"JSON" and 20+size<=len(raw),"GLB JSON")
    return json.loads(raw[20:20+size])

def load(path):
    return json.loads(path.read_text(encoding="utf-8"))

def rows(data):
    raw=bytes(lump(data,0,1)).decode("utf-8","replace")
    result=[]
    for block in re.findall(r'\{([^{}]*)\}',raw):
        pairs=re.findall(r'"([^"\r\n]*)"\s*"([^"\r\n]*)"',block)
        result.append((dict(pairs),[(k,v) for k,v in pairs if k.startswith("On")]))
    return result

def mesh_stats(doc,index):
    out={}
    for p in doc["meshes"][index]["primitives"]:
        name=doc["materials"][p["material"]]["name"]
        count=doc["accessors"][p.get("indices",p["attributes"]["POSITION"])]["count"]//3
        out[name]=out.get(name,0)+count
    return out

def accessor_bytes(path,doc,index):
    raw=path.read_bytes()
    json_length=struct.unpack_from("<I",raw,12)[0]
    a=doc["accessors"][index];v=doc["bufferViews"][a["bufferView"]]
    start=20+json_length+8+v.get("byteOffset",0)+a.get("byteOffset",0)
    widths={"VEC3":3,"VEC2":2}
    require(a["componentType"]==5126 and a["type"] in widths and "byteStride" not in v,"unexpected accessor layout")
    length=a["count"]*widths[a["type"]]*4
    require(start+length<=len(raw),"accessor bounds")
    return raw[start:start+length]

def world_stream_check(groups,root,mapdoc,wm,litdoc):
    valid={}
    degenerate=0
    for name,items in groups.items():
        kept=[]
        for j in range(0,len(items),3):
            a,b,c=(r[0] for r in items[j:j+3])
            u=[b[k]-a[k] for k in range(3)];v=[c[k]-a[k] for k in range(3)]
            n=(u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0])
            if math.sqrt(sum(x*x for x in n))<1e-10:
                degenerate+=1;continue
            kept.extend(items[j:j+3])
        if kept:valid[name]=kept
    checks={}
    for filename,doc,index in (("map.glb",mapdoc,wm),("lit_world.glb",litdoc,0)):
        found=set();bad=[]
        for p in doc["meshes"][index]["primitives"]:
            name=doc["materials"][p["material"]]["name"];found.add(name)
            rows=valid.get(name,[])
            for key,values in (("POSITION",[x for r in rows for x in r[0]]),("TEXCOORD_0",[x for r in rows for x in r[1:3]])):
                expected=struct.pack("<"+"f"*len(values),*values)
                if accessor_bytes(root/filename,doc,p["attributes"][key])!=expected:bad.append(name+":"+key)
        checks[filename]={"matched_surfaces":len(found),"missing":sorted(set(valid)-found),"stream_mismatches":bad}
    return {"degenerate":degenerate,"nondegenerate":sum(len(v)//3 for v in valid.values()),"checks":checks}

def matrix_key(matrix):
    return tuple(round(x,4) for x in matrix)

def audit(apk,root,game=None):
    root=Path(root)
    with zipfile.ZipFile(apk) as z:
        data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
        apm=read_entry(z,"assets/preview_props.bin",32*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    require(load(root/"map_info.json")["map_sha256"]==digest,"BSP digest mismatch")
    original=rows(data)
    original_classes=histogram(r.get("classname","") for r,_ in original)
    extended=extract(data,extended=True)
    actual=load(root/"map_events.json")
    mapdoc=document(root/"map.glb")
    litdoc=document(root/"lit_world.glb")
    wm=next(n["mesh"] for n in mapdoc["nodes"] if n["name"]=="world")
    render=mesh_stats(mapdoc,wm);lit=mesh_stats(litdoc,0)
    groups,skip=world(data)
    streams=world_stream_check(groups,root,mapdoc,wm,litdoc)
    expected={k:len(v)//3 for k,v in groups.items()}
    faces,models,ti,td,strings,table=[lump(data,i,s) for i,s in ((7,56),(14,48),(6,72),(2,32),(43,1),(44,4))]
    names=[];raw=bytes(strings)
    for off, in struct.iter_unpack("<i",table):
        end=raw.find(b"\0",off)
        names.append(raw[off:end].decode("utf-8","replace").lower().replace("\\","/") if end>=0 else "")
    first,count=struct.unpack_from("<2i",models,40)
    flags_hist=collections.Counter();excluded=collections.Counter();excluded_names=collections.Counter();render_faces=0;disp_count=0
    for i in range(first,first+count):
        p=i*56
        _,n,tex,disp=struct.unpack_from("<ihhh",faces,p+4)
        flags,texdata=struct.unpack_from("<ii",ti,tex*72+64)
        flags_hist[hex(flags)]+=1
        name=names[struct.unpack_from("<i",td,texdata*32+12)[0]]
        if flags&0x386:
            excluded[hex(flags)]+=1;excluded_names[name]+=1
        else:
            render_faces+=1
            if disp>=0:disp_count+=1
    missing_tri={k:{"expected":v,"map":render.get(k,0),"lit":lit.get(k,0)} for k,v in expected.items() if render.get(k,0)!=v or lit.get(k,0)!=v}
    # Compare static placements by complete transform, not only counts. Track source model labels.
    static,version=static_props(data,variants=True)
    src=collections.defaultdict(list)
    for name,pose,skin,body in static:src[matrix_key(pose_matrix(pose))].append(name)
    static_nodes=[n for n in mapdoc["nodes"] if n["name"].startswith("prop_")]
    for node in static_nodes:
        key=matrix_key(node.get("matrix",[]))
        if src.get(key):src[key].pop()
    missing_static=histogram(name for a in src.values() for name in a)
    linked={n.get("extras",{}).get("bsp_entity_id") for n in mapdoc["nodes"] if "bsp_entity_id" in n.get("extras",{})}
    model_entities=[(i,r) for i,(r,_) in enumerate(original) if r.get("model","").lower().endswith(".mdl")]
    missing_models=[{"id":i,"class":r.get("classname"),"name":r.get("targetname",""),"model":r.get("model")} for i,r in model_entities if i not in linked]
    brush_entities=[(i,r) for i,(r,_) in enumerate(original) if r.get("model","").startswith("*")]
    brush=collections.Counter(r.get("classname") for _,r in brush_entities)
    submodels=[]
    for i,r in brush_entities:
        try:index=int(r["model"][1:])
        except ValueError:continue
        if 0<index<len(models)//48:
            f,n=struct.unpack_from("<2i",models,index*48+40)
            submodels.append({"id":i,"class":r.get("classname"),"name":r.get("targetname",""),"faces":n})
    ids={e["id"] for e in actual["entities"]}
    raw_ids={i for i,(r,_) in enumerate(original) if r.get("classname")}
    targetnames=collections.defaultdict(list)
    for e in actual["entities"]:
        if e["name"]:targetnames[e["name"].lower()].append(e["cls"])
    inputs=histogram((c+":"+o["input"].lower()) for o in actual["outputs"] for c in (targetnames.get(o["target"].lower()) or ["!self" if o["target"]=="!self" else "unresolved"]))
    files={}
    for filename,keys in [("mission_layout.json",["panels","markers","objectives","spawners"]),("environment_layout.json",["environment"]),("fog_layout.json",["controllers","volumes"]),("color_layout.json",["controllers"]),("ambient_audio.json",["emitters"]),("particle_layout.json",["placements","definitions"]),("world_materials.json",["surfaces"]),("particle_textures.json",["materials"])]:
        p=root/filename
        if p.is_file():
            d=load(p);files[filename]={"digest_ok":d.get("map_sha256")==digest,**{k:len(d.get(k,[])) for k in keys}}
        else:files[filename]={"missing":True}
    matdoc=load(root/"world_materials.json")
    base_names={r["name"] for r in matdoc["surfaces"] if "base" in r and (root/"world_materials"/r["base"]).is_file()}
    prop_indices={n["mesh"] for n in mapdoc["nodes"] if n.get("mesh")!=wm and "mesh" in n}
    prop_mats={p["material"] for i in prop_indices for p in mapdoc["meshes"][i]["primitives"]}
    mats={mapdoc["materials"][i]["name"] for i in prop_mats}
    material_audit={}
    installed_bsp={"found":False}
    if game is not None:
        for directory in ("reactivedrop","swarm"):
            p=Path(game)/directory/"maps/rd-res1forestentrance.bsp"
            if p.is_file() and p.stat().st_size<=64*1024*1024:
                installed_bsp={"found":True,"digest_matches":hashlib.sha256(p.read_bytes()).hexdigest()==digest};break
    if game is not None and Path(game).is_dir():
        from godot_skeletal_export import reader
        from godot_world_materials import resolve
        from collect_preview_materials import normal
        from godot_world_materials import flag
        read_local=reader(Path(game))
        embedded={}
        pak=bytes(lump(data,40,1))
        if pak:
            with zipfile.ZipFile(io.BytesIO(pak)) as z:
                for e in z.infolist()[:8192]:
                    path=normal(e.filename)
                    if path and path.startswith("materials/") and e.file_size<=8*1024*1024:
                        embedded[path]=z.read(e)
        def read(path):return embedded.get(path) or read_local(path)
        for category,nameset in (("world",set(render)),("props",mats)):
            features=collections.Counter();unresolved=[]
            for name in sorted(nameset):
                result=resolve(name,read)
                if result is None:unresolved.append(name);continue
                shader,fields=result
                for k in ("$bumpmap","$normalmap","$envmap","$phong","$basetexture2","$detail","$selfillum","$alphatest","$translucent","$additive","$surfaceprop"):
                    if k in fields and fields[k] not in ("","0"):features[k]+=1
                features["shader:"+shader]+=1
            material_audit[category]={"features":dict(features),"unresolved":unresolved}
    lumps={str(i):struct.unpack_from("<i",data,8+16*i+4)[0] for i in range(64)}
    return {"digest":digest,"installed_bsp":installed_bsp,"world":{"source_faces":count,"render_faces":render_faces,"excluded":dict(excluded),"excluded_materials":dict(excluded_names),"displacements":disp_count,"skipped_displacements":skip,"source_triangles":sum(expected.values()),"map_triangles":sum(render.values()),"lit_triangles":sum(lit.values()),"per_material_diff":missing_tri,"stream_check":streams,"materials":len(render),"base_textures_present":len(base_names),"lightmap":load(root/"lightmap_info.json")},
        "props":{"static_source":len(static),"static_exported":len(static_nodes),"static_missing_by_model":missing_static,"static_version":version,"source_model_entities":len(model_entities),"eligible_model_entities":len(entity_props(data,with_ids=True)),"linked":len(linked),"missing_model_entities":missing_models,"mesh_variants":len(prop_indices),"materials":len(mats),"embedded_textured_materials":sum("baseColorTexture" in mapdoc["materials"][i].get("pbrMetallicRoughness",{}) for i in prop_mats)},
        "brushes":{"bsp_models":len(models)//48,"entities":dict(brush),"submodels":submodels,"bsp_brush_records":len(lump(data,18,12))//12,"brush_contents":histogram(hex(c) for _,_,c in struct.iter_unpack("<iii",lump(data,18,12))),"brush_sides":len(lump(data,19,8))//8},
        "entities":{"source_count":len(raw_ids),"metadata_count":len(ids),"missing_ids":sorted(raw_ids-ids),"classes":original_classes,"raw_outputs":sum(len(o) for _,o in original),"imported_outputs":len(actual["outputs"]),"target_inputs":inputs,"volumes":len(actual["volumes"]),"doors":len(actual["doors"])},
        "materials":material_audit,"layouts":files,"bsp_extra_lump_bytes":{str(i):lumps[str(i)] for i in (15,16,17,20,21,24,35,40,42,45,46,47,48,51,53,54,55,56,57,58,59,60,61,62,63)}}

if __name__=="__main__":
    root=Path(__file__).resolve().parents[1]/".private-assets"
    game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    print(json.dumps(audit(root/"AlienPort-personal.apk",root/"godot-preview",game),indent=2))
