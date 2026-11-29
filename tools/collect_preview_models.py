"""Bounded, private static-prop mesh preview from installed Source assets.

This decodes only rest-pose triangles from conventional PC MDL/VVD/VTX files.
It does not implement animation, physics, model material shaders or a Source runtime.
"""
import hashlib
import math
import re
import struct
from array import array
from collections import Counter

MAX_TRIANGLES = 100000
MAX_MODELS = 128
MAX_INSTANCES = 1024

def need(ok, msg):
    if not ok:
        raise ValueError(msg)

def unpack(fmt, data, offset):
    need(offset >= 0 and offset + struct.calcsize(fmt) <= len(data), "binary range")
    return struct.unpack_from(fmt, data, offset)

def i(data, offset):
    return unpack("<i", data, offset)[0]

def h(data, offset):
    return unpack("<H", data, offset)[0]

def bounds(data, off, count, stride, limit=1000000):
    need(0 <= off <= len(data) and 0 <= count <= limit and off+count*stride <= len(data), "table range")

def static_props(data, variants=False):
    if len(data) < 1036:
        return [], 0
    off, size, _, compressed = unpack("<4i", data, 8+35*16)
    if size < 4 or compressed or off < 0 or off+size > len(data):
        return [], 0
    count = i(data, off)
    bounds(data, off+4, count, 16, 1024)
    for k in range(count):
        ident, flags, version, start, length = unpack("<IHHii", data, off+4+k*16)
        if ident != 0x73707270:
            continue
        if flags&1 or version < 4 or version > 11:
            return [], version
        need(start >= off and length >= 12 and start+length <= off+size, "prop lump range")
        s = data[start:start+length]
        n = i(s, 0)
        bounds(s, 4, n, 128, 65536)
        names = [s[4+128*j:4+128*(j+1)].split(b"\0",1)[0].decode("utf-8","replace").lower().replace("\\","/") for j in range(n)]
        p=4+n*128
        leaves=i(s,p);p+=4
        bounds(s,p,leaves,2,4000000);p+=leaves*2
        total=i(s,p);p+=4
        need(0<=total<=100000,"prop count")
        if not total:
            return [],version
        stride,rem=divmod(len(s)-p,total)
        need(rem==0 and 56<=stride<=88 and stride%4==0,"unsupported prop record")
        props=[]
        for j in range(total):
            row=p+j*stride
            pose=unpack("<6f",s,row)
            idx=h(s,row+24)
            if idx<n and all(math.isfinite(x) and abs(x)<1e7 for x in pose):
                name=names[idx]
                if name.startswith("models/") and name.endswith(".mdl") and not any(x in ("","..",".") or ":" in x for x in name.split("/")):
                    skin=i(s,row+32)
                    props.append((name,pose,max(0,min(skin,65535)),0) if variants else (name,pose))
        return props,version
    return [],0

def material_candidates(mdl, column, skin=0):
    try:
        n, off, dirs, doff, refs, families, soff = unpack("<7i",mdl,204)
        bounds(mdl,off,n,64,4096)
        bounds(mdl,doff,dirs,4,256)
        bounds(mdl,soff,refs*families,2,65536)
        need(0<=column<refs and families>0,"skin column")
        tex=h(mdl,soff+(min(max(skin,0),families-1)*refs+column)*2)
        need(tex<n,"texture index")
        def string(p):
            need(0<=p<len(mdl),"material string")
            end=mdl.find(b"\0",p,p+1024)
            need(end>=0,"material terminator")
            return mdl[p:end].decode("utf-8","replace").replace("\\","/").lower()
        base=off+tex*64
        name=string(base+i(mdl,base))
        prefixes=[string(i(mdl,doff+j*4)).strip("/") for j in range(dirs)]
        return tuple(dict.fromkeys([(p+"/"+name).strip("/") for p in prefixes]+[name]))
    except (ValueError,struct.error):
        return ()

def mdl_triangles(mdl, vvd, vtx, lod_level=0, textured=False, skin=0, bodygroup=0, weighted=False,normal_data=False,light_indices=False):
    need(mdl[:4]==b"IDST" and vvd[:4]==b"IDSV","model magic")
    need(44<=i(mdl,4)<=49 and i(vvd,4)==4 and i(vtx,0)==7,"model version")
    checksum=i(mdl,8)
    need(i(vvd,8)==checksum==i(vtx,16),"model checksum")
    count=i(vvd,16);fix=i(vvd,48);fixoff=i(vvd,52);vertexoff=i(vvd,56)
    bounds(vvd,vertexoff,count,48,65536)
    bounds(vvd,fixoff,fix,12,65536)
    if fix:
        order=[]
        for k in range(fix):
            _,src,n=unpack("<3i",vvd,fixoff+k*12)
            need(src>=0 and n>=0 and src+n<=count and len(order)+n<=count,"VVD fixup")
            order.extend(range(src,src+n))
        need(len(order)==count,"VVD fixup count")
    else:
        order=range(count)
    body,boff=i(mdl,232),i(mdl,236)
    vb,vboff=i(vtx,28),i(vtx,32)
    need(body==vb and body>0,"body count")
    bounds(mdl,boff,body,16,128);bounds(vtx,vboff,vb,8,128)
    def decode(groupstride,stripstride):
        out=[]
        for bi in range(body):
            bp=boff+bi*16;vp=vboff+bi*8
            models=i(mdl,bp+4);vm=i(vtx,vp)
            need(models==vm and models>0,"model count")
            base_index=i(mdl,bp+8)
            need(base_index>0,"bodygroup base")
            selected=(bodygroup//base_index)%models
            model=bp+i(mdl,bp+12)+selected*148;vmodel=vp+i(vtx,vp+4)+selected*8
            bounds(mdl,model,1,148);bounds(vtx,vmodel,1,8)
            meshes=i(mdl,model+72);mesh=model+i(mdl,model+76)
            model_count=i(mdl,model+80);base=i(mdl,model+84)
            need(base>=0 and base%48==0 and model_count>=0 and base//48+model_count<=count,"model vertices")
            base//=48
            numlod=i(vtx,vmodel)
            need(0<numlod<=8,"missing LOD")
            lod=vmodel+i(vtx,vmodel+4)+min(lod_level,numlod-1)*12; bounds(vtx,lod,1,12)
            need(i(vtx,lod)==meshes,"mesh count")
            vmsh=lod+i(vtx,lod+4)
            bounds(mdl,mesh,meshes,116,4096);bounds(vtx,vmsh,meshes,9,4096)
            for mi in range(meshes):
                mp=mesh+mi*116;vmp=vmsh+mi*9
                num=i(mdl,mp+8);start=i(mdl,mp+12)
                candidates=material_candidates(mdl,i(mdl,mp),skin) if textured else ()
                need(0<=start and 0<=num and start+num<=model_count,"mesh vertices")
                groups=i(vtx,vmp);gbase=vmp+i(vtx,vmp+4)
                bounds(vtx,gbase,groups,groupstride,4096)
                for gi in range(groups):
                    g=gbase+gi*groupstride
                    nv,vo,ni,io,ns,so=unpack("<6i",vtx,g)
                    bounds(vtx,g+vo,nv,9,65536);bounds(vtx,g+io,ni,2,600000);bounds(vtx,g+so,ns,stripstride,65536)
                    def vertex(index):
                        ix=h(vtx,g+io+index*2)
                        need(ix<nv,"VTX index")
                        old=h(vtx,g+vo+ix*9+4)
                        need(old<num,"VTX vertex")
                        p=vertexoff+order[base+start+old]*48+16
                        xyz=unpack("<3f",vvd,p)
                        need(all(math.isfinite(v) and abs(v)<1e6 for v in xyz),"model coordinate")
                        if not textured:return xyz
                        uv=unpack("<2f",vvd,p+24)
                        if not all(math.isfinite(x) and abs(x)<1e6 for x in uv):uv=(0,0)
                        if weighted:
                            weights=unpack("<3f",vvd,p-16);ids=unpack("<4B",vvd,p-4)
                            need(1<=ids[3]<=3,"vertex bone count")
                            return xyz,uv,candidates,tuple(zip(ids[:ids[3]],weights[:ids[3]]))
                        if light_indices:
                            return xyz,uv,candidates,order[base+start+old]
                        if normal_data:
                            normal=unpack('<3f',vvd,p+12)
                            need(all(math.isfinite(x) for x in normal) and sum(x*x for x in normal)>.1,'model normal')
                            return xyz,uv,candidates,normal
                        return xyz,uv,candidates
                    for si in range(ns):
                        s=g+so+si*stripstride
                        n,first=unpack("<2i",vtx,s)
                        need(n>=0 and first>=0 and first+n<=ni,"strip indices")
                        flag=vtx[s+18]
                        if flag&1:
                            need(n%3==0,"triangle list")
                            triples=((k,k+1,k+2) for k in range(first,first+n,3))
                        elif flag&2:
                            triples=((k+1,k,k+2) if (k-first)&1 else (k,k+1,k+2) for k in range(first,first+n-2))
                        else:
                            raise ValueError("strip flag")
                        for a,b,c in triples:
                            points=(vertex(a),vertex(b),vertex(c))
                            if len(set(p[0] for p in points) if textured else set(points))<3:
                                continue
                            out.extend(points)
                            need(len(out)<=65536*3,"model triangle limit")
        need(bool(out),"empty model")
        return out
    for gs,ss in ((25,27),(33,35)):
        try:
            return decode(gs,ss)
        except (ValueError, IndexError, struct.error):
            pass
    raise ValueError("unsupported VTX structure")

def transform(point,pose):
    x,y,z,pitch,yaw,roll=pose
    a,b,c=map(math.radians,(pitch,yaw,roll))
    sp,cp,sy,cy,sr,cr=math.sin(a),math.cos(a),math.sin(b),math.cos(b),math.sin(c),math.cos(c)
    u,v,w=point
    return (x+cp*cy*u+(sp*sr*cy-cr*sy)*v+(sp*cr*cy+sr*sy)*w,
            y+cp*sy*u+(sp*sr*sy+cr*cy)*v+(sp*cr*sy-sr*cy)*w,
            z-sp*u+cp*sr*v+cp*cr*w)

def stage_models(data, destination, read, resolve_material=None):
    try:
        props,version=static_props(data)
    except (ValueError,struct.error) as exc:
        return {"props":0,"rendered":0,"reason":str(exc)}
    cache={};triangles=array("f");rendered=0;errors=Counter()
    texture_rows=array("f");material_ids={};resolved={};lod_counts=Counter()
    # Interleave model types so repetitive details cannot consume the entire budget.
    from collections import defaultdict,deque
    groups=defaultdict(deque)
    for name,pose in props:
        groups[name].append(pose)
    ordered=deque(groups)
    while ordered and rendered<MAX_INSTANCES and len(triangles)//9<MAX_TRIANGLES:
        name=ordered.popleft()
        pose=groups[name].popleft()
        if groups[name]:
            ordered.append(name)
        if name not in cache:
            if len(cache)>=MAX_MODELS:
                continue
            root=name[:-4]
            mdl,vvd=read(name),read(root+".vvd")
            vtx=read(root+".dx90.vtx") or read(root+".vtx") or read(root+".sw.vtx")
            try:
                if not (mdl and vvd and vtx):
                    raise ValueError("missing model companion")
                for lod in (2,1,0):
                    try:
                        cache[name]=mdl_triangles(mdl,vvd,vtx,lod_level=lod,textured=resolve_material is not None)
                        lod_counts[lod]+=1
                        break
                    except ValueError:
                        if lod==0:raise
            except (ValueError,struct.error,IndexError) as exc:
                cache[name]=None;errors[str(exc)]+=1
        mesh=cache[name]
        if not mesh or len(triangles)+len(mesh)*3>MAX_TRIANGLES*9:
            continue
        for p in mesh:
            if resolve_material is None:
                triangles.extend(transform(p,pose));continue
            xyz,uv,candidates=p
            triangles.extend(transform(xyz,pose))
            if candidates not in resolved:
                resolved[candidates]=resolve_material(candidates)
            material=resolved[candidates]
            slot=0
            if material:
                if material not in material_ids:material_ids[material]=len(material_ids)+1
                slot=material_ids[material]
            texture_rows.extend((uv[0],uv[1],float(slot)))
        rendered+=1
    if triangles:
        import sys
        if sys.byteorder!="little":
            triangles.byteswap()
        target=destination/"preview_props.bin"
        with target.open("wb") as f:
            f.write(struct.pack("<4sII32s",b"APM2" if resolve_material is not None else b"APM1",rendered,len(triangles)//9,hashlib.sha256(data).digest()))
            if resolve_material is not None:
                f.write(struct.pack("<I",len(material_ids)))
                for material in material_ids:
                    raw=material.encode("utf-8");f.write(struct.pack("<H",len(raw)));f.write(raw)
            triangles.tofile(f)
            if resolve_material is not None:
                if sys.byteorder!="little":texture_rows.byteswap()
                texture_rows.tofile(f)
    return {"version":version,"props":len(props),"model_types":len(groups),"decoded_models":sum(x is not None for x in cache.values()),
            "rendered":rendered,"triangles":len(triangles)//9,"material_types":len(material_ids),"lod_attempts":dict(lod_counts),"errors":dict(errors)}


# Entity props are shown in their initial rest pose; parenting, animation and
# gameplay state are deliberately excluded.
def entity_props(data, with_ids=False):
    if len(data)<1036:return []
    off,length,_,compressed=unpack("<4i",data,8)
    if compressed or off<0 or length<0 or length>8*1024*1024 or off+length>len(data):return []
    raw=data[off:off+length].decode("utf-8","replace")
    allowed={"prop_dynamic","prop_dynamic_override","prop_physics","prop_physics_override",
             "prop_physics_multiplayer","prop_door_rotating","prop_ragdoll","asw_door"}
    tokens=re.finditer(r'//[^\r\n]*|"(?:[^"\\]|\\.)*"|[{}]',raw)
    fields=None;key=None;depth=0;result=[];entity_id=-1
    def vector(value,n):
        try:
            out=tuple(float(x) for x in value.split())
            return out if len(out)==n and all(math.isfinite(x) and abs(x)<1e7 for x in out) else None
        except (ValueError,AttributeError):return None
    def number(value):
        try:return max(0,min(65535,int(value)))
        except (ValueError,TypeError):return 0
    for token in tokens:
        s=token.group()
        if s.startswith("//"):continue
        if s=="{":
            depth+=1
            if depth==1:fields={};key=None;entity_id+=1
        elif s=="}":
            if depth==1 and fields is not None:
                name=fields.get("model","").replace("\\","/").lower()
                origin=vector(fields.get("origin"),3)
                angles=vector(fields.get("angles"),3)
                angle=vector(fields.get("angle"),1)
                if angles is None:angles=(0,angle[0] if angle else 0,0)
                if fields.get("classname") in allowed and not fields.get("parentname") and origin and name.startswith("models/") and name.endswith(".mdl") and len(name)<512 and not any(x in ("",".","..") or ":" in x for x in name.split("/")):
                    record=(name,origin+angles,number(fields.get("skin")),number(fields.get("body")))
                    result.append(record+(entity_id,) if with_ids else record)
                    if len(result)>=2048:break
                fields=None;key=None
            depth=max(0,depth-1)
        elif depth==1 and fields is not None:
            value=s[1:-1]
            if len(value)>8192:continue
            if key is None:key=value.lower()
            else:
                if len(fields)<256:fields[key]=value
                key=None
    return result

# APM4: APM3 mesh layout plus signed BSP entity ID per placement (-1 for static props). Private assets only.
def stage_instances(data,destination,read,resolve_material):
    try:
        props,version=static_props(data,variants=True)
    except (ValueError,struct.error):
        props,version=[],0
    dynamic=entity_props(data,with_ids=True)
    import sys
    from collections import defaultdict
    groups=defaultdict(list)
    for name,pose,skin,body in props:groups[(name,skin,body)].append((pose,-1))
    for name,pose,skin,body,entity_id in dynamic:groups[(name,skin,body)].append((pose,entity_id))
    models=[];instances=[];material_ids={};resolved={};errors=Counter()
    unique_triangles=potential=0
    for (name,skin,body),poses in sorted(groups.items(),key=lambda pair:-len(pair[1])):
        if len(models)>=256 or len(instances)>=8192:break
        root=name[:-4]
        mdl,vvd=read(name),read(root+".vvd")
        vtx=read(root+".dx90.vtx") or read(root+".vtx") or read(root+".sw.vtx")
        mesh=None
        try:
            if not (mdl and vvd and vtx):raise ValueError("missing model companion")
            for lod in (2,1,0):
                try:
                    mesh=mdl_triangles(mdl,vvd,vtx,lod_level=lod,textured=True,skin=skin,bodygroup=body)
                    break
                except ValueError:
                    if lod==0:raise
        except (ValueError,struct.error,IndexError) as exc:
            errors[str(exc)]+=1;continue
        count=len(mesh)//3
        if count<=0 or unique_triangles+count>250000:
            errors["unique triangle budget"]+=1;continue
        xyz=array("f");uvs=array("f")
        for point,uv,candidates in mesh:
            xyz.extend(point)
            if candidates not in resolved:resolved[candidates]=resolve_material(candidates)
            material=resolved[candidates]
            slot=0
            if material:
                if material not in material_ids:material_ids[material]=len(material_ids)+1
                slot=material_ids[material]
            uvs.extend((uv[0],uv[1],float(slot)))
        model_id=len(models);models.append((count,xyz,uvs))
        unique_triangles+=count
        for pose,entity_id in poses[:8192-len(instances)]:
            instances.append((model_id,*pose,entity_id));potential+=count
    if models and instances:
        with (destination/"preview_props.bin").open("wb") as f:
            f.write(struct.pack("<4sII32s",b"APM4",len(models),len(instances),hashlib.sha256(data).digest()))
            f.write(struct.pack("<I",len(material_ids)))
            for name in material_ids:
                raw=name.encode("utf-8");f.write(struct.pack("<H",len(raw)));f.write(raw)
            for count,xyz,uvs in models:
                f.write(struct.pack("<I",count))
                if sys.byteorder!="little":xyz.byteswap();uvs.byteswap()
                xyz.tofile(f);uvs.tofile(f)
            for instance in instances:f.write(struct.pack("<I6fi",*instance))
    return {"version":version,"props":len(props),"entity_props":len(dynamic),"model_types":len(groups),"decoded_models":len(models),
            "instances":len(instances),"linked_entities":sum(row[-1]>=0 for row in instances),"unique_triangles":unique_triangles,"potential_triangles":potential,
            "material_types":len(material_ids),"errors":dict(errors)}
