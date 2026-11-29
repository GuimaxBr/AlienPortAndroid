"""Private Source cubemap and reflection-mask extraction; no original assets published."""
import hashlib,io,json,math,os,re,struct,zipfile
from pathlib import Path
from godot_export import require,read_entry,lump,xyz
from godot_skeletal_export import reader
from godot_world_materials import resolve,flag,number
from godot_prop_materials import png
from collect_preview_materials import normal,material_path
from vtf_tiles import decode_tile
from godot_directional_lighting import save

def image_bytes(fmt,w,h):
    if fmt in (13,20):return ((w+3)//4)*((h+3)//4)*8
    if fmt in (14,15):return ((w+3)//4)*((h+3)//4)*16
    stride={0:4,1:4,2:3,3:3,4:2,5:1,6:2,8:1,11:4,12:4,16:4,17:2,18:2,19:2,21:2,24:8,25:8}.get(fmt)
    require(stride is not None,"unsupported cube image format "+str(fmt))
    return w*h*stride

def cube_faces(data,limit=64):
    require(len(data)>=64 and data[:4]==b"VTF\0","cube VTF signature")
    major,minor,head=struct.unpack_from("<III",data,4)
    w,h,flags,frames,first=struct.unpack_from("<HHIHH",data,16)
    fmt=struct.unpack_from("<i",data,52)[0];mips=data[56]
    require(major==7 and 0<=minor<=5 and 64<=head<=len(data) and w==h and 1<=w<=2048 and frames==1 and flags&0x4000 and 1<=mips<=12,"cube VTF header")
    if minor>=2:require(head>=65 and struct.unpack_from("<H",data,63)[0]==1,"cube depth")
    nfaces=7 if minor<5 and first!=65535 else 6
    off=head
    if minor<3:
        if data[61] and data[62]:off+=image_bytes(struct.unpack_from("<i",data,57)[0],data[61],data[62])
    else:
        require(head>=80,"cube resource header")
        n=struct.unpack_from("<I",data,68)[0]
        require(n<=256 and 80+n*8<=head,"cube resource count")
        off=-1
        for k in range(n):
            p=80+k*8
            if data[p:p+3]==b"\x30\0\0" and not data[p+3]&2:off=struct.unpack_from("<I",data,p+4)[0]
        require(off>=head,"cube image offset")
    level=0
    while level<mips-1 and max(1,w>>level)>limit:level+=1
    for mip in range(mips-1,level,-1):
        side=max(1,w>>mip);off+=nfaces*image_bytes(fmt,side,side)
    side=max(1,w>>level);size=image_bytes(fmt,side,side)
    require(off+nfaces*size<=len(data),"cube image bounds")
    out_side=min(side,limit);faces=[]
    for face in range(6):
        raw=data[off+face*size:off+(face+1)*size]
        if fmt in (24,25):
            pixels=bytearray(out_side*out_side*4)
            for y in range(out_side):
                for x in range(out_side):
                    p=((y*side//out_side)*side+x*side//out_side)*8
                    values=struct.unpack_from("<4e" if fmt==24 else "<4H",raw,p)
                    rgb=[v if fmt==24 else v/4096. for v in values[:3]]
                    require(all(math.isfinite(v) for v in rgb),"nonfinite cube pixel")
                    q=(y*out_side+x)*4
                    pixels[q:q+4]=bytes([round(255*max(0,min(1,v))**(1/2.2)) for v in rgb]+[255])
            faces.append(bytes(pixels))
        else:
            # Isolate one selected mip/face in a minimal ordinary VTF.
            header=bytearray(64);header[:4]=b"VTF\0"
            struct.pack_into("<IIIHHIHH",header,4,7,0,64,side,side,flags&~0x4000,1,0)
            struct.pack_into("<iBi",header,52,fmt,1,-1)
            pixels=decode_tile(bytes(header)+raw,out_side,preserve_alpha=True)
            faces.append(pixels)
    return out_side,faces,{"format":fmt,"source_size":w,"stored_faces":nfaces,"minor":minor}

def cube_atlas(side,faces):
    require(1<=side<=64 and len(faces)==6,"cube atlas layout")
    # One-pixel replicated gutters prevent filtering across unrelated faces.
    tile=side+2;width=tile*3;height=tile*2;pixels=bytearray(width*height*4)
    for face,raw in enumerate(faces):
        require(len(raw)==side*side*4,"cube face size")
        ox=face%3*tile;oy=face//3*tile
        for y in range(tile):
            for x in range(tile):
                a=4*(min(side-1,max(0,y-1))*side+min(side-1,max(0,x-1)))
                b=4*((oy+y)*width+ox+x)
                pixels[b:b+4]=raw[a:a+4]
    return png(width,height,pixels)

def tint(value):
    if not value:return [1.,1.,1.]
    parts=re.findall(r"[-+]?(?:\d*\.\d+|\d+\.?\d*)(?:[eE][-+]?\d+)?",value)
    if len(parts)!=3:return [1.,1.,1.]
    scale=255. if value.strip().startswith("{") else 1.
    return [max(0.,min(8.,float(v)/scale)) for v in parts]

def stage_reflections(apk,destination,game=None):
    destination=Path(destination)
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    require(json.loads((destination/"map_info.json").read_text())["map_sha256"]==digest,"map mismatch")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    local=reader(game);embedded={}
    with zipfile.ZipFile(io.BytesIO(bytes(lump(data,40,1)))) as z:
        for e in z.infolist()[:8192]:
            name=normal(e.filename)
            if name and name.startswith("materials/") and name.endswith((".vtf",".vmt")) and e.file_size<=16*1024*1024:embedded[name]=z.read(e)
    def read(path):return embedded.get(path) or local(path)
    folder=destination/"reflection_materials";folder.mkdir(exist_ok=True)
    probes=[];missing=[];audit=[];rows={"world":[],"props":[]};cubes={};masks={}
    def cube(name):
        if name in cubes:return cubes[name]
        paths=[material_path(name+ext,".vtf") for ext in (".hdr","")]
        errors=[]
        for path in paths:
            raw=read(path)
            if not raw:continue
            try:side,faces,meta=cube_faces(raw)
            except (ValueError,struct.error) as e:errors.append(str(e));continue
            file=hashlib.sha256(path.encode()).hexdigest()[:24]+".png"
            blob=cube_atlas(side,faces);save(folder/file,blob)
            info={"file":file,"side":side,"source":path,"sha256":hashlib.sha256(blob).hexdigest(),**meta}
            cubes[name]=info
            return info
        missing.append({"cube":name,"errors":errors,"candidates":paths})
        return None
    def mask(path):
        if path in masks:return masks[path]
        raw=read(path)
        if not raw:return None
        try:w,h,rgba=decode_tile(raw,256,preserve_alpha=True,frame=0,preserve_aspect=True)
        except (ValueError,struct.error):return None
        file=hashlib.sha256(path.encode()).hexdigest()[:24]+".png"
        blob=png(w,h,rgba);save(folder/file,blob)
        masks[path]={"file":file,"size":[w,h],"sha256":hashlib.sha256(blob).hexdigest()}
        return masks[path]
    for x,y,z,size in struct.iter_unpack("<3iB3x",lump(data,42,16)):
        name=f"maps/rd-res1forestentrance/c{x}_{y}_{z}"
        tex=cube(name)
        variants=[]
        for suffix in (".hdr",""):
            path=material_path(name+suffix,".vtf");raw=read(path)
            if not raw:continue
            item={"source":path,"source_sha256":hashlib.sha256(raw).hexdigest(),"bytes":len(raw)}
            try:
                side,faces,meta=cube_faces(raw)
                item.update(meta)
                item["face_sha256"]=[hashlib.sha256(f).hexdigest() for f in faces]
                item["distinct_rgb"]=[len({f[i:i+3] for i in range(0,len(f),4)}) for f in faces]
                item["mean_rgb"]=[[round(sum(f[k::4])/(side*side),2) for k in range(3)] for f in faces]
            except (ValueError,struct.error) as e:item["error"]=str(e)
            variants.append(item)
        audit.append({"name":name,"variants":variants})
        probes.append({"name":name,"position":xyz((x,y,z)),"size":size,"cube":tex})
    for category,filename,key in (("world","world_materials.json","surfaces"),("props","prop_materials.json","materials")):
        original=json.loads((destination/filename).read_text())
        require(original["map_sha256"]==digest,"reflection map mismatch")
        for row in original[key]:
            result=resolve(row["name"],read)
            require(result is not None,"unresolved reflection VMT")
            _,f=result
            env=f.get("$envmap","").lower().replace("\\","/")
            if not env:continue
            entry={"name":row["name"],"env":env,"tint":tint(f.get("$envmaptint")),"contrast":number(f.get("$envmapcontrast"),0,0,1),"saturation":number(f.get("$envmapsaturation"),1,0,2),"fresnel":number(f.get("$fresnelreflection"),1,0,1),"mask_mode":2 if flag(f,"$normalmapalphaenvmapmask") else 1 if flag(f,"$basealphaenvmapmask") else 0}
            if env!="env_cubemap":entry["cube"]=cube(env)
            if f.get("$envmapmask"):
                tex=mask(material_path(f["$envmapmask"],".vtf"))
                if tex:entry["mask"]=tex;entry["mask_mode"]=3
                else:missing.append({"mask":f["$envmapmask"],"name":row["name"]})
            rows[category].append(entry)
    report={"map_sha256":digest,"probes":probes,"world":rows["world"],"props":rows["props"],"cubes":cubes,"missing":missing}
    save(destination/"reflection_audit.json",json.dumps({"map_sha256":digest,"probes":audit},separators=(",",":")).encode())
    save(destination/"reflection_lighting.json",json.dumps(report,separators=(",",":")).encode())
    return {"probes":len(probes),"world":len(rows["world"]),"props":len(rows["props"]),"cubes":len(cubes),"missing":missing}
