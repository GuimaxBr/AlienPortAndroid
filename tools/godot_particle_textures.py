"""Stage original particle material textures without changing existing PCF metadata."""
import hashlib,json,math,os,struct,zlib
from pathlib import Path
from godot_export import require
from godot_skeletal_export import reader
from godot_world_materials import resolve,flag
from collect_preview_materials import material_path,normal
from vtf_tiles import decode_tile

TILE=128
def png(width,height,raw):
    require(len(raw)==width*height*4,"particle image length")
    def chunk(tag,value):
        return struct.pack(">I",len(value))+tag+value+struct.pack(">I",zlib.crc32(tag+value)&0xffffffff)
    rows=b"".join(b"\0"+raw[i:i+width*4] for i in range(0,len(raw),width*4))
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">2I5B",width,height,8,6,0,0,0))+chunk(b"IDAT",zlib.compress(rows))+chunk(b"IEND",b"")

def materials(definitions):
    names=set()
    def walk(node):
        a=node.get("attrs",{})
        if a.get("material"):names.add(normal(a["material"]))
        for child in a.get("children",[]):
            if isinstance(child.get("attrs",{}).get("child"),dict):walk(child["attrs"]["child"])
    for row in definitions.values():walk(row["definition"])
    return sorted(n for n in names if n)

def sheet(raw):
    """VTF resource 0x10: sequence headers and timed UV rectangles (v0/v1)."""
    if struct.unpack_from("<i",raw,8)[0]<3:return []
    head=struct.unpack_from("<i",raw,12)[0]
    count=struct.unpack_from("<i",raw,68)[0]
    require(0<=count<=256 and 80+count*8<=head<=len(raw),"sheet resource header")
    for i in range(count):
        p=80+i*8
        if raw[p:p+3]!=b"\x10\0\0":continue
        require(not raw[p+3]&2,"inline sheet")
        off=struct.unpack_from("<I",raw,p+4)[0]
        require(head<=off<=len(raw)-4,"sheet offset")
        size=struct.unpack_from("<I",raw,off)[0];off+=4
        require(8<=size<=1024*1024 and off+size<=len(raw),"sheet size")
        data=raw[off:off+size]
        version,n=struct.unpack_from("<II",data)
        require(version in (0,1) and 1<=n<=64,"sheet version")
        q=8;sequences=[]
        for _ in range(n):
            idx,clamp,frames,duration=struct.unpack_from("<IIIf",data,q);q+=16
            require(1<=frames<=128 and math.isfinite(duration) and duration>0,"sheet sequence")
            rects=[]
            for _ in range(frames):
                time,left,top,right,bottom=struct.unpack_from("<5f",data,q)
                q+=20 if version==0 else 68
                require(q<=len(data) and all(math.isfinite(x) for x in (time,left,top,right,bottom)) and 0<=left<right<=1 and 0<=top<bottom<=1 and time>=0,"sheet rect")
                rects.append((time,left,top,right,bottom))
            sequences.append((idx,rects))
        require(q==len(data),"sheet trailing")
        return min(sequences,key=lambda x:x[0])[1]
    return []

def crop_atlas(raw,rects):
    source=decode_tile(raw,512,True,frame=0)
    out=bytearray()
    for _,l,t,r,b in rects:
        for y in range(TILE):
            sy=min(511,int((t+(b-t)*(y+.5)/TILE)*512))
            for x in range(TILE):
                sx=min(511,int((l+(r-l)*(x+.5)/TILE)*512))
                p=(sy*512+sx)*4
                out.extend(source[p:p+4])
    return bytes(out)

def collect(names,read):
    rows={};blobs={};missing=[]
    for name in names:
        result=resolve(name,read)
        if result is None:missing.append(name);continue
        shader,fields=result
        path=material_path(fields.get("$basetexture",""),".vtf")
        raw=read(path) if path else None
        if not raw or len(raw)<65:missing.append(name);continue
        frames=struct.unpack_from("<H",raw,24)[0]
        if not 1<=frames<=64:missing.append(name);continue
        try:
            rects=sheet(raw) if frames==1 else []
            if rects:
                require(len(rects)<=64,"sheet frame budget")
                pixels=crop_atlas(raw,rects)
                frames=len(rects)
            else:
                pixels=b"".join(decode_tile(raw,TILE,True,frame=i) for i in range(frames))
        except (ValueError,struct.error):
            missing.append(name);continue
        filename=hashlib.sha256(raw).hexdigest()[:24]+".png"
        blobs[filename]=png(TILE,TILE*frames,pixels)
        rows[name]={"file":filename,"frames":frames,"sheet_frames":len(rects),"frame_times":[r[0] for r in rects],"additive":flag(fields,"$additive"),"translucent":flag(fields,"$translucent"),"shader":shader,"source_width":struct.unpack_from("<H",raw,16)[0],"source_height":struct.unpack_from("<H",raw,18)[0],"texture":path}
    return rows,blobs,missing

def stage_particle_textures(destination,game=None):
    destination=Path(destination)
    layout=json.loads((destination/"particle_layout.json").read_text(encoding="utf-8"))
    info=json.loads((destination/"map_info.json").read_text(encoding="utf-8"))
    require(layout["map_sha256"]==info["map_sha256"],"particle map mismatch")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    rows,blobs,missing=collect(materials(layout["definitions"]),reader(game))
    folder=destination/"particle_textures";folder.mkdir(exist_ok=True)
    for name,blob in blobs.items():
        path=folder/name
        if path.exists():require(path.read_bytes()==blob,"particle texture differs")
        else:
            with path.open("xb") as f:f.write(blob)
    output=destination/"particle_textures.json"
    meta={"map_sha256":info["map_sha256"],"materials":rows}
    if output.exists():require(json.loads(output.read_text(encoding="utf-8"))==meta,"particle texture layout differs")
    else:
        with output.open("x",encoding="utf-8") as f:json.dump(meta,f,ensure_ascii=True)
    return {"materials":rows,"missing":missing,"bytes":sum(map(len,blobs.values()))}
