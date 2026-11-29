"""Export Source first-style irradiance into a padded lightmap atlas and UV2 world.
Approximate RGBExp32 display conversion; not full Source HDR/material parity.
Private local use only.
"""
import hashlib
import json
import math
import struct
import zlib

SIZE=2048

def decode(channel, exponent):
    return round(255 * min(1.0, math.ldexp(channel / 255.0, exponent)) ** (1.0/2.2))

def rgb_png(width,height,raw):
    def chunk(tag,data):
        return struct.pack(">I",len(data))+tag+data+struct.pack(">I",zlib.crc32(tag+data)&0xffffffff)
    rows=b"".join(b"\0"+raw[i:i+width*3] for i in range(0,len(raw),width*3))
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">2I5B",width,height,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(rows))+chunk(b"IEND",b"")

class Atlas:
    def __init__(self,data):
        from godot_export import lump
        self.samples=lump(data,8,4)
        self.hdr=lump(data,53,4)
        self.hdr_faces=lump(data,58,56)
        self.pixels=bytearray(SIZE*SIZE*3)
        self.x=4;self.y=0;self.row=4
        self.counts={"ldr":0,"hdr":0,"missing":0,"overflow":0}
        for j in range(3):
            for i in range(3):
                a=3*(j*SIZE+i);self.pixels[a:a+3]=b"\xff"*3
    @staticmethod
    def valid(faces,p,flags,samples):
        off=struct.unpack_from("<i",faces,p+20)[0]
        w,h=struct.unpack_from("<2i",faces,p+36)
        return off>=0 and not flags&0x400 and faces[p+16]!=255 and 0<=w<512 and 0<=h<512 and off+4*(w+1)*(h+1)<=len(samples)
    def face(self,faces,p,flags,texinfo,tex):
        source=self.samples;kind="ldr"
        if not self.valid(faces,p,flags,source):
            if len(self.hdr_faces)!=len(faces) or bytes(faces[p:p+16])!=bytes(self.hdr_faces[p:p+16]) or not self.valid(self.hdr_faces,p,flags,self.hdr):
                self.counts["missing"]+=1;return None
            faces=self.hdr_faces;source=self.hdr;kind="hdr"
        off=struct.unpack_from("<i",faces,p+20)[0]
        ms,mt,w,h=struct.unpack_from("<4i",faces,p+28);w+=1;h+=1
        if self.x+w+2>SIZE:self.x=0;self.y+=self.row;self.row=0
        if self.y+h+2>SIZE:
            self.counts["overflow"]+=1;self.counts["missing"]+=1;return None
        x=self.x+1;y=self.y+1
        for j in range(-1,h+1):
            for i in range(-1,w+1):
                a=off+4*(min(h-1,max(0,j))*w+min(w-1,max(0,i)))
                exp=struct.unpack_from("<b",source,a+3)[0]
                b=3*((y+j)*SIZE+x+i)
                self.pixels[b:b+3]=bytes(decode(source[a+k],exp) for k in range(3))
        self.x+=w+2;self.row=max(self.row,h+2)
        self.counts[kind]+=1
        return x,y,w,h,ms,mt,struct.unpack_from("<8f",texinfo,tex*72+32)
    @staticmethod
    def uv(tile,v):
        if tile is None:return (1.5/SIZE,1.5/SIZE)
        x,y,w,h,ms,mt,vec=tile
        s=sum(vec[k]*v[k] for k in range(3))+vec[3]-ms
        t=sum(vec[k+4]*v[k] for k in range(3))+vec[7]-mt
        if not math.isfinite(s) or not math.isfinite(t):return (1.5/SIZE,1.5/SIZE)
        return ((x+.5+max(0,min(w-1,s)))/SIZE,(y+.5+max(0,min(h-1,t)))/SIZE)

def export(data,tile):
    from godot_export import Glb,world
    atlas=Atlas(data)
    groups,skipped=world(data,atlas)
    g=Glb(tile)
    g.node("lit_world",g.mesh(groups,"lit_world"))
    report={"map_sha256":hashlib.sha256(data).hexdigest(),"size":SIZE,"faces":atlas.counts,"triangles":sum(len(v)//3 for v in groups.values()),"skipped_displacements":skipped}
    return g.bytes(),rgb_png(SIZE,SIZE,atlas.pixels),report

def stage_lightmaps(apk,destination):
    from pathlib import Path
    import zipfile
    from godot_export import read_entry,require
    destination=Path(destination)
    info=json.loads((destination/"map_info.json").read_text(encoding="utf-8"))
    outputs=[destination/n for n in ("lit_world.glb","world_lightmap.png","lightmap_info.json")]
    if any(p.exists() for p in outputs):
        require(all(p.is_file() for p in outputs),"partial lightmap stage; preserve and inspect existing files")
        report=json.loads(outputs[2].read_text(encoding="utf-8"))
        require(report["map_sha256"]==info["map_sha256"],"existing lightmap map mismatch")
        return {"status":"existing, preserved"}
    with zipfile.ZipFile(apk) as z:
        data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
        require(hashlib.sha256(data).hexdigest()==info["map_sha256"],"project map mismatch")
        def tile(name):
            try:return read_entry(z,"assets/preview_materials/"+hashlib.sha256(name.encode()).hexdigest()+".rgba",64*64*4)
            except KeyError:return None
        model,png,report=export(data,tile)
    created=[]
    try:
        for path,blob in zip(outputs,(model,png,json.dumps(report,indent=2).encode())):
            with path.open("xb") as stream:
                created.append(path)
                stream.write(blob)
    except Exception:
        for path in created:path.unlink(missing_ok=True)
        raise
    return report
