"""Recover compiled per-vertex static-prop lighting from original VHV v2 files.

Source VRAD writes DX90 VTX strip-group vertices in body/model/LOD/mesh/group
order. Validate checksum, group counts, LODs and each rendered vertex against
the existing model's exact position and texture coordinates. One atlas stores
the authored colors, sharing geometry across placed instances.
"""
import hashlib,io,json,math,os,struct,zipfile
from pathlib import Path
from collections import defaultdict,deque
from godot_export import require,read_entry,lump,xyz,pose_matrix
from collect_preview_models import static_props,mdl_triangles
from godot_skeletal_export import reader
from godot_lightmaps import rgb_png

WIDTH=2048
def vhv(raw,checksum):
    require(len(raw)>=40 and len(raw)%512==0,"VHV header size")
    ver,check,flags,stride,nverts,nmesh=struct.unpack_from("<6I",raw)
    require(ver==2 and check==checksum and stride==4 and 0<nmesh<=65536 and 40+nmesh*28<=len(raw),"VHV header")
    groups=[];total=0;end=(40+nmesh*28+511)&~511
    for i in range(nmesh):
        lod,count,offset=struct.unpack_from("<III",raw,40+i*28)
        require(lod<8 and count<=65536 and offset==end and offset+count*4<=len(raw),"VHV group")
        groups.append((lod,count,raw[offset:offset+count*4]))
        end=offset+count*4;total+=count
    require(total==nverts,"VHV total")
    return groups

def vtx_groups(mdl,vvd,vtx,headers):
    def i(b,p):return struct.unpack_from("<i",b,p)[0]
    def h(b,p):return struct.unpack_from("<H",b,p)[0]
    def bounds(b,p,n,stride):require(p>=0 and 0<=n<=65536 and p+n*stride<=len(b),"VTX group bounds")
    count=i(vvd,16);fix=i(vvd,48);fixoff=i(vvd,52)
    order=[]
    if fix:
        bounds(vvd,fixoff,fix,12)
        for k in range(fix):
            _,start,n=struct.unpack_from("<3i",vvd,fixoff+k*12)
            require(0<=start<=count and 0<=n<=count-start,"VVD fixup")
            order.extend(range(start,start+n))
    else:order=list(range(count))
    require(len(order)==count,"VVD order")
    expected=[(lod,n) for lod,n,_ in headers]
    for stride in (25,33):
        try:
            groups=[]
            body,boff=i(mdl,232),i(mdl,236);vb,vboff=i(vtx,28),i(vtx,32)
            require(body==vb and 0<body<=128,"VTX bodies")
            bounds(mdl,boff,body,16);bounds(vtx,vboff,body,8)
            for bi in range(body):
                bp=boff+bi*16;vp=vboff+bi*8
                models=i(mdl,bp+4)
                require(models==i(vtx,vp) and 0<models<=128,"VTX models")
                for mi in range(models):
                    model=bp+i(mdl,bp+12)+mi*148;vm=vp+i(vtx,vp+4)+mi*8
                    bounds(mdl,model,1,148);bounds(vtx,vm,1,8)
                    meshes=i(mdl,model+72);mp=model+i(mdl,model+76)
                    base=i(mdl,model+84);nverts=i(mdl,model+80)
                    require(base>=0 and base%48==0 and base//48+nverts<=count,"VVD model range")
                    base//=48
                    lods=i(vtx,vm)
                    require(0<lods<=8,"VTX lod count")
                    for li in range(lods):
                        lod=vm+i(vtx,vm+4)+li*12;bounds(vtx,lod,1,12)
                        require(i(vtx,lod)==meshes,"VTX mesh count")
                        vmp=lod+i(vtx,lod+4);bounds(vtx,vmp,meshes,9);bounds(mdl,mp,meshes,116)
                        for k in range(meshes):
                            mesh=mp+k*116;vmesh=vmp+k*9
                            n=i(mdl,mesh+8);start=i(mdl,mesh+12)
                            require(0<=start and 0<=n and start+n<=nverts,"VVD mesh range")
                            ng=i(vtx,vmesh);gp=vmesh+i(vtx,vmesh+4);bounds(vtx,gp,ng,stride)
                            for gi in range(ng):
                                g=gp+gi*stride;nv,vo=struct.unpack_from("<2i",vtx,g)
                                bounds(vtx,g+vo,nv,9)
                                ids=[]
                                for ix in range(nv):
                                    old=h(vtx,g+vo+ix*9+4)
                                    require(old<n,"VTX original vertex")
                                    ids.append(order[base+start+old])
                                groups.append((li,nv,ids))
            if [(li,nv) for li,nv,_ in groups]==expected:return groups
        except (ValueError,struct.error,IndexError):pass
    raise ValueError("VHV/VTX group sequence mismatch")

def stage_static_lighting(apk,destination,game=None):
    destination=Path(destination)
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    require(json.loads((destination/"map_info.json").read_text())["map_sha256"]==digest,"map mismatch")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    read=reader(game)
    static,_=static_props(data,variants=True)
    require(len(static)==300,"original static placement count")
    raw=(destination/"map_visual.glb").read_bytes();size=struct.unpack_from("<I",raw,12)[0]
    doc=json.loads(raw[20:20+size]);binary=bytearray(raw[28+size:])
    def key(m):return tuple(round(x,4) for x in m)
    by_pose=defaultdict(deque)
    for i,(name,pose,skin,body) in enumerate(static):by_pose[key(pose_matrix(pose))].append((i,name,skin,body))
    mapping={};unmatched=[]
    for node in doc["nodes"]:
        name=node.get("name","")
        if not name.startswith("prop_"):continue
        group=by_pose[key(node["matrix"])]
        if not group:unmatched.append(name);continue
        require(len({row[1:] for row in group})==1,"ambiguous static transform")
        mapping[name]=(node,group.popleft())
    require(len(mapping)==len(static) and not unmatched,"static placement mapping")
    def stream(index):
        a=doc["accessors"][index];v=doc["bufferViews"][a["bufferView"]]
        require(a["componentType"]==5126 and a["type"] in ("VEC2","VEC3") and "byteStride" not in v,"vertex stream format")
        off=v.get("byteOffset",0)+a.get("byteOffset",0)
        n=a["count"]*(2 if a["type"]=="VEC2" else 3)*4
        require(off+n<=len(binary),"vertex stream bounds")
        return bytes(binary[off:off+n])
    def pack(rows):return b"".join(struct.pack("<"+"f"*len(row),*row) for row in rows)
    variants={};missing=[];records=[];pixels=bytearray();color_ranges=[]
    pak=zipfile.ZipFile(io.BytesIO(bytes(lump(data,40,1))))
    def match_mesh(mesh_index,name,skin,body,mdl,vvd,vtx):
        mesh=doc["meshes"][mesh_index]
        old=[(stream(p["attributes"]["POSITION"]),stream(p["attributes"]["TEXCOORD_0"]),doc["materials"][p["material"]]["name"]) for p in mesh["primitives"]]
        valid_names={m for _,_,m in old}
        for lod in (2,1,0):
            try:rows=mdl_triangles(mdl,vvd,vtx,lod_level=lod,textured=True,skin=skin,bodygroup=body,light_indices=True)
            except ValueError:continue
            groups=defaultdict(list)
            for j in range(0,len(rows),3):
                tri=rows[j:j+3];a,b,c=[xyz(r[0]) for r in tri]
                u=[b[k]-a[k] for k in range(3)];v=[c[k]-a[k] for k in range(3)]
                cross=(u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0])
                if sum(x*x for x in cross)<1e-20:continue
                candidates=[p for p in tri[0][2] if p in valid_names]
                if not candidates:continue
                groups[candidates[0]].extend(tri)
            result=[]
            for pos,uv,mat in old:
                verts=groups[mat]
                if pack(xyz(r[0]) for r in verts)!=pos or pack(r[1] for r in verts)!=uv:break
                result.append([r[3] for r in verts])
            if len(result)==len(old):return result
        raise ValueError("source geometry/UV mismatch")
    def append_uv(mesh_index,ids,compact):
        for primitive,indices in zip(doc["meshes"][mesh_index]["primitives"],ids):
            require("TEXCOORD_1" not in primitive["attributes"],"existing prop UV2")
            b=pack(((compact[i]%WIDTH)/WIDTH,(compact[i]//WIDTH)/WIDTH) for i in indices)
            binary.extend(b"\0"*(-len(binary)%4));offset=len(binary);binary.extend(b)
            v=len(doc["bufferViews"]);doc["bufferViews"].append({"buffer":0,"byteOffset":offset,"byteLength":len(b),"target":34962})
            a=len(doc["accessors"]);doc["accessors"].append({"bufferView":v,"componentType":5126,"count":len(indices),"type":"VEC2"})
            primitive["attributes"]["TEXCOORD_1"]=a
    for label,(node,(index,name,skin,body)) in mapping.items():
        mi=node["mesh"]
        try:
            if mi not in variants:
                root=name[:-4];mdl,vvd,vtx=read(name),read(root+".vvd"),(read(root+".dx90.vtx") or read(root+".vtx") or read(root+".sw.vtx"))
                require(mdl and vvd and vtx,"source companions")
                headers=vhv(pak.read(f"sp_hdr_{index}.vhv"),struct.unpack_from("<I",mdl,8)[0])
                groups=vtx_groups(mdl,vvd,vtx,headers)
                ids=match_mesh(mi,name,skin,body,mdl,vvd,vtx)
                used=sorted({i for group in ids for i in group})
                compact={i:j for j,i in enumerate(used)}
                variants[mi]=(name,skin,body,struct.unpack_from("<I",mdl,8)[0],groups,ids,used,compact)
            variant=variants[mi]
            require(variant[:3]==(name,skin,body),"shared variant mismatch")
            _,_,_,checksum,groups,ids,used,compact=variant
            headers=vhv(pak.read(f"sp_hdr_{index}.vhv"),checksum)
            require([(a,b) for a,b,_ in groups]==[(a,b) for a,b,_ in headers],"VHV instance layout mismatch")
            colors={}
            for (_,_,indices),(_,_,payload) in zip(groups,headers):
                for j,vid in enumerate(indices):
                    b,g,r,a=payload[j*4:j*4+4]
                    value=bytes((r,g,b))
                    require(vid not in colors or colors[vid]==value,"inconsistent duplicate VHV color")
                    colors[vid]=value
            require(all(i in colors for i in used),"VHV rendered vertex missing")
            rows=(len(used)+WIDTH-1)//WIDTH;offset=len(pixels)//(WIDTH*3)
            require(offset+rows<=2048,"static lighting atlas budget")
            region=bytearray(rows*WIDTH*3)
            for j,i in enumerate(used):region[j*3:j*3+3]=colors[i]
            pixels.extend(region)
            color_ranges.append((min(min(colors[i]) for i in used),max(max(colors[i]) for i in used)))
            records.append({"node":label,"index":index,"mesh":doc["meshes"][mi]["name"],"row":offset,"vertices":len(used),"rows":rows})
        except (ValueError,struct.error,KeyError,IndexError) as e:
            missing.append({"node":label,"index":index,"model":name,"reason":str(e)})
    used_meshes={mapping[r["node"]][0]["mesh"] for r in records}
    for mi in used_meshes:
        variant=variants[mi];append_uv(mi,variant[5],variant[7])
    if not records or not pixels:
        example=pak.read("sp_hdr_0.vhv")
        audit={"map_sha256":digest,"matched":0,"total":len(static),"missing":missing,"first_header_words":list(struct.unpack_from("<16I",example)),"first_file_bytes":len(example)}
        path=destination/"static_lighting_audit_v2.json"
        blob=json.dumps(audit,separators=(",",":")).encode()
        if not path.exists():
            with path.open("xb") as f:f.write(blob)
        return {"matched":0,"total":len(static),"diagnostic":"static_lighting_audit.json"}
    height=len(pixels)//(WIDTH*3)
    image=rgb_png(WIDTH,height,pixels)
    binary.extend(b"\0"*(-len(binary)%4));doc["buffers"][0]["byteLength"]=len(binary)
    j=json.dumps(doc,separators=(",",":")).encode();j+=b" "*(-len(j)%4)
    mesh=struct.pack("<4sII",b"glTF",2,28+len(j)+len(binary))+struct.pack("<I4s",len(j),b"JSON")+j+struct.pack("<I4s",len(binary),b"BIN\0")+binary
    report={"map_sha256":digest,"matched":len(records),"total":len(static),"meshes":len(used_meshes),"records":records,"missing":missing,"width":WIDTH,"height":height,"vertices":sum(r["vertices"] for r in records),"color_min":min(v[0] for v in color_ranges),"color_max":max(v[1] for v in color_ranges)}
    for name,blob in (("map_prop_lit.glb",mesh),("static_light_atlas.png",image),("static_lighting.json",json.dumps(report,separators=(",",":")).encode())):
        p=destination/name
        if p.exists():require(p.read_bytes()==blob,"existing VHV resource differs")
        else:
            with p.open("xb") as f:f.write(blob)
    return {"matched":len(records),"total":len(static),"missing":len(missing),"height":height}
