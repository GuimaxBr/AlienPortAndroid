"""Recover original VVD normals; preserve existing GLB geometry and placements.
Match source model variants by authored transform and exact surface streams.
"""
import hashlib,io,json,math,os,struct,zipfile
from pathlib import Path
from collections import defaultdict
from godot_export import read_entry,require,lump,xyz,basis,pose_matrix
from collect_preview_models import static_props,entity_props,mdl_triangles
from godot_skeletal_export import reader
from godot_world_materials import resolve

def stage_prop_normals(apk,destination,game=None):
    destination=Path(destination)
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    require(json.loads((destination/"map_info.json").read_text())["map_sha256"]==digest,"map mismatch")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    read=reader(game)
    raw=(destination/"map.glb").read_bytes();size=struct.unpack_from("<I",raw,12)[0]
    doc=json.loads(raw[20:20+size]);binary=bytearray(raw[28+size:])
    static,version=static_props(data,variants=True)
    def transform_key(m):return tuple(round(x,4) for x in m)
    by_pose=defaultdict(set)
    for name,pose,skin,body in static:by_pose[transform_key(pose_matrix(pose))].add((name,skin,body))
    entities={i:(name,skin,body) for name,pose,skin,body,i in entity_props(data,with_ids=True)}
    candidates=defaultdict(set)
    for node in doc["nodes"]:
        name=node.get("name","")
        if name.startswith("prop_"):candidates[node["mesh"]].update(by_pose[transform_key(node["matrix"])])
        elif name.startswith("entity_"):
            if int(name[7:]) in entities:candidates[node["mesh"]].add(entities[int(name[7:])])
    def stream(accessor):
        a=doc["accessors"][accessor];v=doc["bufferViews"][a["bufferView"]]
        require(a["componentType"]==5126 and a["type"] in ("VEC2","VEC3") and "byteStride" not in v,"normal accessor")
        start=v.get("byteOffset",0)+a.get("byteOffset",0)
        n=a["count"]*(2 if a["type"]=="VEC2" else 3)*4
        require(start+n<=len(binary),"normal stream range")
        return bytes(binary[start:start+n])
    def pack(rows):return b"".join(struct.pack("<"+"f"*len(row),*row) for row in rows)
    cache={}
    def source(variant,lod):
        key=variant,lod
        if key in cache:return cache[key]
        name,skin,body=variant;root=name[:-4]
        mdl,vvd=read(name),read(root+".vvd")
        vtx=read(root+".dx90.vtx") or read(root+".vtx") or read(root+".sw.vtx")
        try:
            require(mdl and vvd and vtx,"model companions")
            rows=mdl_triangles(mdl,vvd,vtx,lod_level=lod,textured=True,skin=skin,bodygroup=body,normal_data=True)
            groups=defaultdict(list)
            for j in range(0,len(rows),3):
                tri=rows[j:j+3]
                a,b,c=[xyz(r[0]) for r in tri]
                u=tuple(b[k]-a[k] for k in range(3));v=tuple(c[k]-a[k] for k in range(3))
                cross=(u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0])
                if sum(x*x for x in cross)<1e-20:continue
                # Match surfaces by exact geometry/UV stream, independent of importer-renamed material.
                groups[tri[0][2]].extend(tri)
            streams=[]
            for verts in groups.values():
                pos=pack(xyz(r[0]) for r in verts);uv=pack(r[1] for r in verts)
                normals=[]
                for row in verts:
                    normal=basis(row[3]);length=math.sqrt(sum(x*x for x in normal))
                    normals.append(tuple(x/length for x in normal))
                streams.append((pos,uv,pack(normals)))
            cache[key]=streams
        except (ValueError,struct.error,IndexError):cache[key]=[]
        return cache[key]
    records=[];missing=[];replaced=0
    for index,variants in candidates.items():
        mesh=doc["meshes"][index]
        old=[(stream(p["attributes"]["POSITION"]),stream(p["attributes"]["TEXCOORD_0"])) for p in mesh["primitives"]]
        found=None
        for variant in sorted(variants):
            for lod in (2,1,0):
                source_streams=source(variant,lod)
                normals=[]
                for pos,uv in old:
                    matched=[n for p,t,n in source_streams if p==pos and t==uv]
                    if len(matched)!=1:break
                    normals.append(matched[0])
                if len(normals)==len(old):
                    found=(variant,lod,normals);break
            if found:break
        if not found:
            missing.append({"mesh":mesh["name"],"variants":[list(v) for v in sorted(variants)]});continue
        variant,lod,normals=found
        count=0
        for primitive,normal in zip(mesh["primitives"],normals):
            original=primitive["attributes"]["NORMAL"]
            accessor=doc["accessors"][original];view=doc["bufferViews"][accessor["bufferView"]]
            start=view.get("byteOffset",0)+accessor.get("byteOffset",0)
            require(len(normal)==accessor["count"]*12,"normal count")
            binary[start:start+len(normal)]=normal
            count+=accessor["count"]
        replaced+=count
        records.append({"mesh":mesh["name"],"source":variant[0],"skin":variant[1],"body":variant[2],"lod":lod,"vertices":count})
    require(records,"no source normals recovered")
    # Inventory original compiled lighting and detail-prop game lumps.
    pak=bytes(lump(data,40,1));vhv=[]
    if pak:
        with zipfile.ZipFile(io.BytesIO(pak)) as z:
            vhv=[{"path":e.filename,"bytes":e.file_size} for e in z.infolist() if e.filename.lower().endswith((".vhv",".vhw"))]
    off,length,_,_=struct.unpack_from("<4i",data,8+35*16)
    n=struct.unpack_from("<i",data,off)[0];game_lumps=[]
    require(0<=n<=1024,"game lumps")
    for i in range(n):
        ident,flags,ver,start,size=struct.unpack_from("<IHHii",data,off+4+i*16)
        game_lumps.append({"id":ident.to_bytes(4,"big").decode("ascii","replace"),"version":ver,"bytes":size,"flags":flags})
    metadata={"map_sha256":digest,"matched":len(records),"total":len(candidates),"vertices":replaced,"meshes":records,"missing":missing,"static_lighting":vhv,"game_lumps":game_lumps}
    j=json.dumps(doc,separators=(",",":"),allow_nan=False).encode();j+=b" "*(-len(j)%4)
    blob=struct.pack("<4sII",b"glTF",2,12+8+len(j)+8+len(binary))+struct.pack("<I4s",len(j),b"JSON")+j+struct.pack("<I4s",len(binary),b"BIN\0")+binary
    metadata["glb_sha256"]=hashlib.sha256(blob).hexdigest()
    for name,value in (("map_visual.glb",blob),("prop_normals.json",json.dumps(metadata,separators=(",",":")).encode())):
        p=destination/name
        if p.exists():require(p.read_bytes()==value,"existing normal resource differs")
        else:
            with p.open("xb") as f:f.write(value)
    return {"matched":len(records),"total":len(candidates),"vertices":replaced,"missing":missing,"static_lighting":len(vhv),"game_lumps":game_lumps}
