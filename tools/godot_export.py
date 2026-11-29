"""Convert the private native preview APK into a separate local Godot project.
No engine install, launch, upload or changes to the original APK.
"""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import struct
import tempfile
import zipfile
import zlib
from collections import defaultdict
from array import array

from collect_preview_models import transform
from godot_project_template import write_template

ROOT=Path(__file__).resolve().parents[1]
PRIVATE=ROOT/".private-assets"
SCALE=.0254

def require(ok,msg):
    if not ok:raise ValueError(msg)

def lump(data,index,stride):
    off,n,_,compressed=struct.unpack_from("<4i",data,8+index*16)
    require(not compressed and off>=0 and n>=0 and off+n<=len(data) and n%stride==0,"BSP lump "+str(index))
    return memoryview(data)[off:off+n]

def xyz(p):
    return (p[0]*SCALE,p[2]*SCALE,-p[1]*SCALE)

def basis(p):
    return (p[0],p[2],-p[1])

def displacement(corners,di,dv,dt,index,face,vertex_alpha=False):
    require(len(corners)==4 and 0<=index<len(di)//176,"displacement face")
    p=index*176
    first,first_tri,power=struct.unpack_from("<3i",di,p+12)
    require(2<=power<=4 and struct.unpack_from("<H",di,p+36)[0]==face,"displacement layout")
    cells=1<<power;side=cells+1
    require(first>=0 and first+side*side<=len(dv)//20 and first_tri>=0 and first_tri+cells*cells*2<=len(dt)//2,"displacement range")
    start_position=struct.unpack_from("<3f",di,p)
    start=min(range(4),key=lambda i:sum((corners[i][k]-start_position[k])**2 for k in range(3)))
    require(sum((corners[start][k]-start_position[k])**2 for k in range(3))<4,"displacement corner")
    flat=[];points=[];alphas=[]
    for row in range(side):
        for col in range(side):
            u=col/cells;v=row/cells
            base=tuple((corners[start][k]*(1-v)+corners[(start+1)%4][k]*v)*(1-u)+(corners[(start+3)%4][k]*(1-v)+corners[(start+2)%4][k]*v)*u for k in range(3))
            nx,ny,nz,distance=struct.unpack_from("<4f",dv,(first+row*side+col)*20)
            actual=tuple(base[k]+distance*n for k,n in enumerate((nx,ny,nz)))
            require(all(math.isfinite(x) and abs(x)<=1e7 for x in actual),"displacement vertex")
            flat.append(base);points.append(actual)
            if vertex_alpha:alphas.append(max(0.,min(1.,struct.unpack_from('<f',dv,(first+row*side+col)*20+16)[0]/255.)))
    indices=[];tri=0
    for row in range(cells):
        for col in range(cells):
            a=row*side+col;b=a+side;c=a+1;d=b+1
            pairs=((a,b,d),(a,d,c)) if a%2==0 else ((a,b,c),(b,d,c))
            for triple in pairs:
                if not struct.unpack_from("<H",dt,(first_tri+tri)*2)[0]&32:indices.extend(triple)
                tri+=1
    return [(points[i],flat[i],alphas[i]) if vertex_alpha else (points[i],flat[i]) for i in indices]

def world(data,lightmaps=None,model_index=0,vertex_alpha=False):
    require(len(data)>=1036 and data[:4]==b"VBSP" and 19<=struct.unpack_from("<i",data,4)[0]<=21,"BSP header")
    vertices,edges,surf,faces,models,ti,td,strings,table=[lump(data,i,s) for i,s in ((3,12),(12,4),(13,4),(7,56),(14,48),(6,72),(2,32),(43,1),(44,4))]
    names=[]
    raw=bytes(strings)
    for (off,) in struct.iter_unpack("<i",table):
        end=raw.find(b"\0",off,off+1024) if 0<=off<len(raw) else -1
        names.append(raw[off:end].decode("utf-8","replace").replace("\\","/").lower() if end>=0 else "")
    require(0<=model_index<len(models)//48,"BSP model index")
    first,count=struct.unpack_from("<2i",models,model_index*48+40)
    require(0<=first and 0<=count<=300000 and first+count<=len(faces)//56,"face range")
    groups=defaultdict(list);skipped=0;triangles=0
    try:di,dv,dt=(lump(data,i,stride) for i,stride in ((26,176),(33,20),(48,2)))
    except ValueError:di=dv=dt=b''
    for f in range(first,first+count):
        p=f*56
        start,n,tex,disp=struct.unpack_from("<ihhh",faces,p+4)
        require(3<=n<=1024 and start>=0 and start+n<=len(surf)//4 and 0<=tex<len(ti)//72,"face indices")
        flags,texdata=struct.unpack_from("<ii",ti,tex*72+64)
        if flags&0x386:continue
        name="";w=h=1
        if 0<=texdata<len(td)//32:
            idx,w,h=struct.unpack_from("<3i",td,texdata*32+12)
            if 0<=idx<len(names) and w>0 and h>0:name=names[idx]
            else:w=h=1
        uv=struct.unpack_from("<8f",ti,tex*72)
        points=[];last=None;first_vertex=None
        for j in range(n):
            se=struct.unpack_from("<i",surf,(start+j)*4)[0]
            require(abs(se)<len(edges)//4,"surfedge")
            a,b=struct.unpack_from("<2H",edges,abs(se)*4)
            if se<0:a,b=b,a
            require(a<len(vertices)//12 and b<len(vertices)//12 and (last is None or a==last),"edge chain")
            if first_vertex is None:first_vertex=a
            last=b
            v=struct.unpack_from("<3f",vertices,a*12)
            require(all(math.isfinite(x) and abs(x)<1e7 for x in v),"vertex")
            points.append(v)
        require(last==first_vertex,"open face")
        if disp>=0:
            try:rows=displacement(points,di,dv,dt,disp,f,vertex_alpha)
            except (ValueError,struct.error):
                skipped+=1;continue
        else:rows=[(v,v) for j in range(1,n-1) for v in (points[0],points[j],points[j+1])]
        triangles+=len(rows)//3;require(triangles<=300000,"triangle budget")
        light_tile=lightmaps.face(faces,p,flags,ti,tex) if lightmaps is not None else None
        for point in rows:
            actual,v=point[:2]
            row=(xyz(actual),(sum(uv[k]*v[k] for k in range(3))+uv[3])/w,(sum(uv[k+4]*v[k] for k in range(3))+uv[7])/h)
            if lightmaps is not None:row+= (lightmaps.uv(light_tile,v),)
            if vertex_alpha:
                require(lightmaps is not None,'terrain alpha requires lightmap UVs')
                row+=(point[2] if len(point)>2 else 0.,)
            groups[name].append(row)
    require(groups,"empty world")
    return groups,skipped

def png(raw):
    require(len(raw)==64*64*4,"tile size")
    def chunk(tag,value):
        return struct.pack(">I",len(value))+tag+value+struct.pack(">I",zlib.crc32(tag+value)&0xffffffff)
    rows=b"".join(b"\0"+raw[i:i+256] for i in range(0,len(raw),256))
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">2I5B",64,64,8,6,0,0,0))+chunk(b"IDAT",zlib.compress(rows))+chunk(b"IEND",b"")

class Glb:
    def __init__(self,tile):
        self.tile=tile;self.bin=bytearray();self.materials={}
        self.doc={"asset":{"version":"2.0","generator":"AlienPort offline converter"},"scene":0,
                  "scenes":[{"nodes":[]}],"nodes":[],"meshes":[],"materials":[],"bufferViews":[],"accessors":[],
                  "images":[],"textures":[],"samplers":[{"wrapS":10497,"wrapT":10497}]}
    def add(self,key,item):
        a=self.doc[key];a.append(item);return len(a)-1
    def view(self,raw,target=None):
        self.bin.extend(b"\0"*(-len(self.bin)%4));off=len(self.bin);self.bin.extend(raw)
        v={"buffer":0,"byteOffset":off,"byteLength":len(raw)}
        if target:v["target"]=target
        return self.add("bufferViews",v)
    def accessor(self,values,width,position=False):
        require(values and all(math.isfinite(x) for x in values),"invalid mesh data")
        v=array("f",values)
        if os.sys.byteorder!="little":v.byteswap()
        a={"bufferView":self.view(v.tobytes(),34962),"componentType":5126,"count":len(values)//width,"type":"VEC"+str(width)}
        if position:
            a["min"]=[min(values[k::width]) for k in range(width)]
            a["max"]=[max(values[k::width]) for k in range(width)]
        return self.add("accessors",a)
    def material(self,name):
        if name in self.materials:return self.materials[name]
        pbr={"metallicFactor":0,"roughnessFactor":1,"baseColorFactor":[.7,.7,.7,1]}
        raw=self.tile(name) if name else None
        if raw is not None:
            image=self.add("images",{"bufferView":self.view(png(raw)),"mimeType":"image/png"})
            texture=self.add("textures",{"source":image,"sampler":0})
            pbr.update(baseColorFactor=[1,1,1,1],baseColorTexture={"index":texture})
        m=self.add("materials",{"name":name or "untextured","pbrMetallicRoughness":pbr,"doubleSided":True})
        self.materials[name]=m
        return m
    def mesh(self,groups,name):
        primitives=[]
        for material,rows in groups.items():
            require(len(rows)%3==0,"triangle rows")
            pos=[];uv=[];normal=[];uv2=[];colors=[]
            for j in range(0,len(rows),3):
                a,b,c=(r[0] for r in rows[j:j+3])
                u=[b[k]-a[k] for k in range(3)];v=[c[k]-a[k] for k in range(3)]
                n=(u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0])
                length=math.sqrt(sum(t*t for t in n))
                if length<1e-10:continue
                for row in rows[j:j+3]:
                    p,s,t=row[:3]
                    pos.extend(p);uv.extend((s,t));normal.extend(x/length for x in n)
                    if len(row)>=4:uv2.extend(row[3])
                    if len(row)==5:colors.extend((1.,1.,1.,row[4]))
            if pos:
                attributes={"POSITION":self.accessor(pos,3,True),"NORMAL":self.accessor(normal,3),"TEXCOORD_0":self.accessor(uv,2)}
                if uv2:
                    require(len(uv2)==len(uv),"UV2 count")
                    attributes["TEXCOORD_1"]=self.accessor(uv2,2)
                if colors:
                    require(len(colors)//4==len(pos)//3,"vertex color count")
                    attributes["COLOR_0"]=self.accessor(colors,4)
                primitives.append({"attributes":attributes,"material":self.material(material)})
        require(primitives,"empty mesh")
        return self.add("meshes",{"name":name,"primitives":primitives})
    def node(self,name,mesh,matrix=None,entity_id=-1):
        node={"name":name,"mesh":mesh}
        if matrix:node["matrix"]=matrix
        if entity_id>=0:node["extras"]={"bsp_entity_id":entity_id}
        self.doc["scenes"][0]["nodes"].append(self.add("nodes",node))
    def bytes(self):
        self.bin.extend(b"\0"*(-len(self.bin)%4))
        self.doc["buffers"]=[{"byteLength":len(self.bin)}]
        if not self.doc["images"]:
            for key in ("images","textures","samplers"):self.doc.pop(key)
        raw=json.dumps(self.doc,separators=(",",":"),allow_nan=False).encode()
        raw+=b" "*(-len(raw)%4)
        return struct.pack("<4sII",b"glTF",2,12+8+len(raw)+8+len(self.bin))+struct.pack("<I4s",len(raw),b"JSON")+raw+struct.pack("<I4s",len(self.bin),b"BIN\0")+self.bin

def pose_matrix(pose):
    # Conjugate Source rotation into glTF coordinates: (X,Y,Z)->(X,Z,-Y).
    rotation=(0,0,0,*pose[3:])
    columns=[basis(transform(a,rotation)) for a in ((1,0,0),(0,0,1),(0,-1,0))]
    return [v for col in columns for v in (*col,0)]+[*xyz(pose[:3]),1]

def props(raw,data,glb):
    require(len(raw)>=48,"APM header")
    magic,nm,np,digest=struct.unpack_from("<4sII32s",raw)
    require(magic in (b"APM3",b"APM4") and digest==hashlib.sha256(data).digest() and 1<=nm<=256 and 1<=np<=8192,"APM validation")
    p=44;count=struct.unpack_from("<I",raw,p)[0];p+=4
    require(count<=768,"APM materials");names=[""]
    for _ in range(count):
        n=struct.unpack_from("<H",raw,p)[0];p+=2
        require(0<n<=1024 and p+n<=len(raw),"APM name")
        names.append(raw[p:p+n].decode("utf-8","replace"));p+=n
    meshes=[];triangles=0
    for i in range(nm):
        n=struct.unpack_from("<I",raw,p)[0];p+=4
        triangles+=n;require(1<=n<=65536 and triangles<=250000 and p+n*72<=len(raw),"APM mesh")
        groups=defaultdict(list);uvstart=p+n*36
        for j in range(0,n*3,3):
            rows=[];slots=[]
            for k in range(j,j+3):
                pt=struct.unpack_from("<3f",raw,p+k*12)
                u,v,slot=struct.unpack_from("<3f",raw,uvstart+k*12)
                require(math.isfinite(slot) and slot==int(slot) and 0<=slot<len(names),"APM slot")
                slots.append(int(slot));rows.append((xyz(pt),u,v))
            require(len(set(slots))==1,"APM mixed triangle material")
            groups[names[slots[0]]].extend(rows)
        p+=n*72;meshes.append(glb.mesh(groups,"prop_mesh_"+str(i)))
    stride=32 if magic==b"APM4" else 28
    require(len(raw)-p==np*stride,"APM placement length")
    ids=set()
    for i in range(np):
        model,*pose=struct.unpack_from("<I6f",raw,p+i*stride)
        eid=struct.unpack_from("<i",raw,p+i*stride+28)[0] if stride==32 else -1
        require(model<nm and all(math.isfinite(x) and abs(x)<1e7 for x in pose) and -1<=eid<100000 and (eid<0 or eid not in ids),"APM placement")
        if eid>=0:ids.add(eid)
        glb.node("entity_"+str(eid) if eid>=0 else "prop_"+str(i),meshes[model],pose_matrix(pose),eid)
    return np,len(ids),triangles

def read_entry(z,name,limit):
    info=z.getinfo(name);require(info.file_size<=limit,"APK entry limit")
    return z.read(info)

def convert(apk,destination):
    destination.mkdir(parents=True,exist_ok=True)
    with zipfile.ZipFile(apk) as z:
        data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
        def tile(name):
            path="assets/preview_materials/"+hashlib.sha256(name.encode()).hexdigest()+".rgba"
            try:return read_entry(z,path,64*64*4)
            except KeyError:return None
        g=Glb(tile);groups,skipped=world(data)
        g.node("world",g.mesh(groups,"world"))
        np,linked,unique=props(read_entry(z,"assets/preview_props.bin",32*1024*1024),data,g)
        raw=bytes(lump(data,0,1)).decode("utf-8","replace")
        center=(0,0,0)
        for block in re.findall(r"\{([^{}]*)\}",raw):
            fields=dict(re.findall(r'"([^"]*)"\s+"([^"]*)"',block))
            if fields.get("classname") in ("info_player_start","asw_marine_spawn","info_player_marine_spawn"):
                try:
                    p=tuple(float(x) for x in fields["origin"].split())
                    if len(p)==3 and all(math.isfinite(x) for x in p):center=xyz(p);break
                except (KeyError,ValueError):pass
        info={"map_sha256":hashlib.sha256(data).hexdigest(),"camera_center":center,"world_triangles":sum(len(v)//3 for v in groups.values()),"skipped_displacement_faces":skipped,"props":np,"linked_entities":linked,"unique_prop_triangles":unique,"materials":len(g.materials),"textured_materials":len(g.doc["images"]),"godot_execution_verified":False}
        (destination/"map.glb").write_bytes(g.bytes())
        (destination/"map_info.json").write_text(json.dumps(info,indent=2),encoding="utf-8")
        from godot_actor_export import actor_glb
        actors=[]
        for filename,name in (("preview_marine.bin","marine"),("preview_actor.bin","drone")):
            try:
                source=read_entry(z,"assets/"+filename,10*1024*1024)
            except KeyError:
                continue
            blob,actor=actor_glb(source,data,tile,name)
            (destination/(name+".glb")).write_bytes(blob)
            actors.append(actor)
        info["actors"]=actors
        (destination/"map_info.json").write_text(json.dumps(info,indent=2),encoding="utf-8")
        from godot_map_events import extract
        events=extract(data)
        (destination/"map_events.json").write_text(json.dumps(events,ensure_ascii=True),encoding="utf-8")
        info["map_events"]={k:len(events[k]) for k in ("entities","outputs","volumes","doors")}
        (destination/"map_info.json").write_text(json.dumps(info,indent=2),encoding="utf-8")
        from godot_lightmaps import stage_lightmaps
        info["lightmaps"]=stage_lightmaps(apk,destination)
        (destination/"map_info.json").write_text(json.dumps(info,indent=2),encoding="utf-8")
        from godot_audio_export import stage_audio
        info["audio"]=stage_audio(apk,destination)
        (destination/"map_info.json").write_text(json.dumps(info,indent=2),encoding="utf-8")
        write_template(destination)
        return info

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--personal-use",action="store_true",required=True)
    args=parser.parse_args()
    if os.environ.get("CI") or os.environ.get("GITHUB_ACTIONS"):parser.error("private assets not allowed in public CI")
    target=PRIVATE/"godot-preview"
    if target.exists():parser.error("godot-preview already exists; preserve it before regenerating")
    with tempfile.TemporaryDirectory(dir=PRIVATE,prefix="godot-stage-") as tmp:
        stage=Path(tmp)/"project"
        report=convert(PRIVATE/"AlienPort-personal.apk",stage)
        stage.rename(target)
    print(json.dumps(report,indent=2))
    print("Open in Godot: "+str(target/"project.godot"))

if __name__=="__main__":main()
