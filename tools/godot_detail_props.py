"""Reconstruct compiled Source detail sprites using exact BSP v4 placements.
Static screen-aligned orientation approximates the default overhead camera;
cross and triangular shapes use bounded equivalent geometry.
"""
import hashlib,io,json,math,os,struct,zipfile
from pathlib import Path
from collections import defaultdict,Counter
from godot_export import Glb,read_entry,require,lump,xyz
from godot_map_audit import rows
from collect_preview_models import transform
from godot_world_materials import resolve
from collect_preview_materials import normal,material_path
from godot_skeletal_export import reader
from godot_prop_materials import png
from vtf_tiles import decode_tile

def detail(data):
    off,length,_,_=struct.unpack_from("<4i",data,8+35*16)
    count=struct.unpack_from("<i",data,off)[0];require(0<=count<=1024,"game lump count")
    raw=None
    for i in range(count):
        ident,flags,version,start,n=struct.unpack_from("<IHHii",data,off+4+i*16)
        if ident==0x64707270:
            require(flags==0 and version==4 and off<=start and start+n<=off+length,"detail lump")
            raw=data[start:start+n];break
    require(raw is not None,"detail props absent")
    p=0
    def take(n,stride):
        nonlocal p
        require(0<=n<=100000 and p+n*stride<=len(raw),"detail range")
        q=raw[p:p+n*stride];p+=n*stride;return q
    def count():
        return struct.unpack("<i",take(1,4))[0]
    n=count();models=[v.split(b"\0",1)[0].decode("utf-8","replace") for v in (take(1,128) for _ in range(n))]
    n=count();sprites=[struct.unpack("<8f",take(1,32)) for _ in range(n)]
    n=count();records=[]
    for i in range(n):
        a=take(1,52)
        origin=struct.unpack_from("<3f",a);angles=struct.unpack_from("<3f",a,12)
        index,leaf=struct.unpack_from("<2H",a,24)
        color=tuple(a[28:31]);exp=struct.unpack_from("<b",a,31)[0]
        rgb=tuple(min(1.,math.ldexp(v/255.,exp))**(1/2.2) for v in color)
        style=struct.unpack_from("<I",a,32)[0];style_count,sway,shape_angle,shape_size,orientation=a[36:41]
        kind=a[44];scale=struct.unpack_from("<f",a,48)[0]
        require(kind<=3 and orientation<=2 and all(math.isfinite(v) and abs(v)<1e7 for v in (*origin,*angles)) and math.isfinite(scale),"detail record")
        require(index<len(models if kind==0 else sprites),"detail dictionary index")
        records.append({"id":i,"origin":origin,"angles":angles,"index":index,"leaf":leaf,"rgb":rgb,"styles":style,"style_count":style_count,"sway":sway,"shape_angle":shape_angle,"shape_size":shape_size,"orientation":orientation,"type":kind,"scale":scale})
    require(p==len(raw),"detail trailing data")
    return models,sprites,records

def stage_detail_props(apk,destination,game=None):
    destination=Path(destination)
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    require(json.loads((destination/"map_info.json").read_text())["map_sha256"]==digest,"map mismatch")
    models,sprites,records=detail(data)
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    local=reader(game);embedded={}
    pak=bytes(lump(data,40,1))
    if pak:
        with zipfile.ZipFile(io.BytesIO(pak)) as z:
            for e in z.infolist()[:8192]:
                name=normal(e.filename)
                if name and name.startswith("materials/") and name.endswith((".vmt",".vtf")) and e.file_size<=16*1024*1024:embedded[name]=z.read(e)
    def read(p):return embedded.get(p) or local(p)
    world=next(r for r,_ in rows(data) if r.get("classname")=="worldspawn")
    name=world.get("detailmaterial","detail/detailsprites") or "detail/detailsprites"
    mat=resolve(name,read)
    require(mat,"detail material absent")
    path=material_path(mat[1].get("$basetexture",""),".vtf")
    tex=read(path);require(tex,"detail sprite texture absent")
    w,h,rgba=decode_tile(tex,512,preserve_alpha=True,frame=0,preserve_aspect=True)
    source_w,source_h=struct.unpack_from("<2H",tex,16)
    ratio=max(1,source_w/source_h)
    groups=defaultdict(list);missing=[];used=Counter()
    for row in records:
        if row["type"]==0:
            missing.append({"id":row["id"],"model":models[row["index"]]});continue
        scale=row["scale"]
        require(0<scale<=64,"detail scale")
        lx,ty,rx,by,u0,v0,u1,v1=sprites[row["index"]]
        require(all(math.isfinite(v) for v in (lx,ty,rx,by,u0,v0,u1,v1)),"detail sprite bounds")
        lx*=scale;ty*=scale;rx*=scale;by*=scale
        v0*=ratio;v1*=ratio
        # Source flips a random subset of sprites. Use stable BSP ID parity.
        if row["id"]%2==0:u0,u1=u1,u0
        o=row["origin"];a=row["angles"];rgb=row["rgb"]
        cell=tuple(math.floor(v/12.) for v in xyz(o)[::2])
        if row["type"]==1 and row["orientation"]!=0:
            # Default Source camera yaw90, right +X. Keep vertical facing.
            angles=[(0,90,0)]
        elif row["type"]==1:angles=[a]
        elif row["type"]==2:angles=[a,(a[0],a[1]+90,a[2])]
        else:angles=[(a[0],a[1]+i*120,a[2]) for i in range(3)]
        for ang in angles:
            pose=(*o,*ang)
            # local right is -Y, up +Z; retain original sprite extents.
            corners=[(lx,ty,u0,v0),(lx,by,u0,v1),(rx,by,u1,v1),(rx,ty,u1,v0)]
            for index in (0,1,2,0,2,3):
                x,y,u,v=corners[index]
                p=xyz(transform((0,-x,y),pose))
                groups[cell].append((p,u,v,rgb))
        used[row["type"]]+=1
    require(groups and sum(len(v) for v in groups.values())<=500000,"detail geometry budget")
    class DetailGlb(Glb):
        def material(self,key):
            if key in self.materials:return self.materials[key]
            im=self.add("images",{"bufferView":self.view(png(w,h,rgba)),"mimeType":"image/png"})
            texture=self.add("textures",{"source":im,"sampler":0})
            m=self.add("materials",{"name":"detail_sprite","pbrMetallicRoughness":{"baseColorTexture":{"index":texture},"metallicFactor":0,"roughnessFactor":1},"doubleSided":True,"alphaMode":"MASK","alphaCutoff":.5})
            self.materials[key]=m;return m
        def detail_mesh(self,verts,name):
            attrs={"POSITION":self.accessor([x for r in verts for x in r[0]],3,True),"TEXCOORD_0":self.accessor([x for r in verts for x in r[1:3]],2),"COLOR_0":self.accessor([x for r in verts for x in (*r[3],1.)],4)}
            return self.add("meshes",{"name":name,"primitives":[{"attributes":attrs,"material":self.material("detail")} ]})
    g=DetailGlb(lambda _:None);cells=[]
    for cell,verts in sorted(groups.items()):
        label="detail_"+str(len(cells));g.node(label,g.detail_mesh(verts,label))
        center=[sum(r[0][i] for r in verts)/len(verts) for i in range(3)]
        cells.append({"name":label,"center":center,"triangles":len(verts)//3})
    blob=g.bytes()
    report={"map_sha256":digest,"source_count":len(records),"model_dict":models,"sprite_dict_count":len(sprites),"types":dict(Counter(r["type"] for r in records)),"orientation":dict(Counter(r["orientation"] for r in records)),"rendered":sum(used.values()),"missing":missing,"cells":cells,"texture":{"name":name,"path":path,"size":[w,h],"original_size":[source_w,source_h],"shader":mat[0],"fields":mat[1]},"lighting_style_records":sum(r["style_count"]>0 for r in records),"glb_sha256":hashlib.sha256(blob).hexdigest()}
    for filename,value in (("map_details.glb",blob),("map_details.json",json.dumps(report,separators=(",",":")).encode())):
        p=destination/filename
        if p.exists():require(p.read_bytes()==value,"existing detail resource differs")
        else:
            with p.open("xb") as f:f.write(value)
    return {"source_count":len(records),"rendered":sum(used.values()),"types":report["types"],"missing":len(missing),"cells":len(cells)}
