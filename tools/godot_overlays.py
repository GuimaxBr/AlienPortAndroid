"""Project BSP overlays onto their authored face list, preserving original UVs.
Piecewise affine interpolation across the four authored UV corners.
"""
import hashlib,io,json,math,os,struct,zipfile
from pathlib import Path
from collections import defaultdict
from godot_export import Glb,lump,require,read_entry,xyz,displacement
from godot_skeletal_export import reader
from godot_world_materials import resolve,rgba_png
from collect_preview_materials import material_path,normal
from vtf_tiles import decode_tile

def sub(a,b):return tuple(x-y for x,y in zip(a,b))
def dot(a,b):return sum(x*y for x,y in zip(a,b))
def cross(a,b):return (a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0])
def unit(a):
    n=math.sqrt(dot(a,a));require(n>1e-8,"overlay basis");return tuple(x/n for x in a)
def det(a,b):return a[0]*b[1]-a[1]*b[0]
def clip(poly,a,b,sign):
    if not poly:return []
    result=[]
    def distance(p):return sign*det(sub(b,a),sub(p[0],a))
    prev=poly[-1];d=distance(prev)
    for cur in poly:
        q=distance(cur)
        if (q>=-1e-6)!=(d>=-1e-6):
            u=d/(d-q)
            result.append(tuple(tuple(x+(y-x)*u for x,y in zip(v,w)) for v,w in zip(prev,cur)))
        if q>=-1e-6:result.append(cur)
        prev=cur;d=q
    return result

def projected(triangle,corners,uvs,origin,u,v,n,offset):
    poly=[((dot(sub(flat,origin),u),dot(sub(flat,origin),v)),actual) for actual,flat in triangle]
    out=[]
    for ids in ((0,1,2),(0,2,3)):
        a,b,c=[corners[i] for i in ids]
        area=det(sub(b,a),sub(c,a))
        if abs(area)<1e-8:continue
        p=poly
        for k in range(3):p=clip(p,corners[ids[k]],corners[ids[(k+1)%3]],1 if area>0 else -1)
        def vertex(row):
            xy,point=row
            s=det(sub(xy,a),sub(c,a))/area
            t=det(sub(b,a),sub(xy,a))/area
            tex=tuple(uvs[ids[0]][i]*(1-s-t)+uvs[ids[1]][i]*s+uvs[ids[2]][i]*t for i in range(2))
            return (xyz(tuple(point[i]+n[i]*offset for i in range(3))),*tex)
        for i in range(1,len(p)-1):
            triple=[vertex(p[k]) for k in (0,i,i+1)]
            d=cross(sub(triple[1][0],triple[0][0]),sub(triple[2][0],triple[0][0]))
            if dot(d,d)>1e-14:out.extend(triple)
    return out

def build(data,read):
    vertices,edges,surf,faces,ti,td,strings,table,overlays,di,dv,dt=[lump(data,i,s) for i,s in ((3,12),(12,4),(13,4),(7,56),(6,72),(2,32),(43,1),(44,4),(45,352),(26,176),(33,20),(48,2))]
    names=[]
    raw=bytes(strings)
    for (off,) in struct.iter_unpack("<i",table):
        end=raw.find(b"\0",off,off+1024)
        require(0<=off<end,"overlay material string")
        names.append(raw[off:end].decode("utf-8","replace").replace("\\","/").lower())
    def face(f):
        require(0<=f<len(faces)//56,"overlay face index")
        start,count,tex,disp=struct.unpack_from("<ihhh",faces,f*56+4)
        require(3<=count<=1024 and 0<=start and start+count<=len(surf)//4,"overlay face edges")
        pts=[]
        for i in range(start,start+count):
            edge=struct.unpack_from("<i",surf,i*4)[0]
            require(abs(edge)<len(edges)//4,"overlay edge")
            index=struct.unpack_from("<2H",edges,abs(edge)*4)[int(edge<0)]
            require(index<len(vertices)//12,"overlay vertex")
            pts.append(struct.unpack_from("<3f",vertices,index*12))
        if disp>=0:return displacement(pts,di,dv,dt,disp,f)
        return [(p,p) for i in range(1,count-1) for p in (pts[0],pts[i],pts[i+1])]
    records=[];groups=defaultdict(list);materials={};missing=[]
    for p in range(0,len(overlays),352):
        id,tex,packed=struct.unpack_from("<ihH",overlays,p)
        count=packed&0x3fff;order=packed>>14
        require(0<count<=64 and 0<=tex<len(ti)//72,"overlay face count")
        fs=struct.unpack_from("<"+str(count)+"i",overlays,p+8)
        td_index=struct.unpack_from("<i",ti,tex*72+68)[0]
        require(0<=td_index<len(td)//32,"overlay texdata")
        name_index=struct.unpack_from("<i",td,td_index*32+12)[0]
        require(0<=name_index<len(names),"overlay material")
        name=names[name_index]
        uv=struct.unpack_from("<4f",overlays,p+264)
        pts=[struct.unpack_from("<3f",overlays,p+280+12*i) for i in range(4)]
        origin=struct.unpack_from("<3f",overlays,p+328)
        n=unit(struct.unpack_from("<3f",overlays,p+340))
        u=unit(tuple(pts[i][2] for i in range(3)))
        v=unit(cross(n,u))
        if pts[3][2]>0.5:v=tuple(-x for x in v)
        corners=[p[:2] for p in pts]
        uvs=[(uv[0],uv[2]),(uv[0],uv[3]),(uv[1],uv[3]),(uv[1],uv[2])]
        mesh=[]
        for f in fs:
            tri=face(f)
            for j in range(0,len(tri),3):
                mesh.extend(projected(tri[j:j+3],corners,uvs,origin,u,v,n,.15+.08*order))
        records.append({"id":id,"material":name,"order":order,"faces":list(fs),"triangles":len(mesh)//3,"position":xyz(origin)})
        if not mesh:continue
        if name not in materials:
            mat=resolve(name,read)
            path=material_path(mat[1].get("$basetexture",""),".vtf") if mat else None
            source=read(path) if path else None
            if source:
                try:materials[name]=(rgba_png(decode_tile(source,256,preserve_alpha=True,frame=0)),mat[0],mat[1])
                except (ValueError,struct.error):materials[name]=None
            else:materials[name]=None
            if materials[name] is None:missing.append(name)
        if materials[name] is not None:groups[(name,order)].extend(mesh)
    require(groups and len(records)<=1024,"overlay budget")
    require(sum(len(v) for v in groups.values())<=300000,"overlay geometry budget")
    class OverlayGlb(Glb):
        def material(self,key):
            if key in self.materials:return self.materials[key]
            name,order=key
            image,shader,fields=materials[name]
            im=self.add("images",{"bufferView":self.view(image),"mimeType":"image/png"})
            tex=self.add("textures",{"source":im,"sampler":0})
            m=self.add("materials",{"name":name+"__"+str(order),"pbrMetallicRoughness":{"baseColorTexture":{"index":tex},"metallicFactor":0,"roughnessFactor":1},"doubleSided":True,"alphaMode":"BLEND"})
            self.materials[key]=m;return m
    g=OverlayGlb(lambda _:None)
    g.node("overlays",g.mesh(groups,"overlays"))
    return g.bytes(),records,[{"name":n,"shader":m[1],"fields":m[2]} for n,m in materials.items() if m is not None],missing

def stage_overlays(apk,destination,game=None):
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
                if name and name.startswith("materials/") and name.endswith((".vmt",".vtf")) and e.file_size<=16*1024*1024:embedded[name]=z.read(e)
    blob,records,mats,missing=build(data,lambda p:embedded.get(p) or local(p))
    report=json.loads(json.dumps({"map_sha256":digest,"overlays":records,"materials":mats,"missing":missing,"glb_sha256":hashlib.sha256(blob).hexdigest()}))
    for name,raw in (("map_overlays.glb",blob),("map_overlays.json",json.dumps(report,separators=(",",":")).encode())):
        p=destination/name
        if p.exists():require(p.read_bytes()==raw,"existing overlay resource differs")
        else:
            with p.open("xb") as f:f.write(raw)
    return {"overlays":len(records),"nonempty":sum(bool(r["triangles"]) for r in records),"triangles":sum(r["triangles"] for r in records),"materials":len(mats),"missing":missing}
