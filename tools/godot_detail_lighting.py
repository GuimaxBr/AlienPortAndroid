"""Recover HDR detail light styles, preserving original sprite geometry and texture."""
import hashlib,json,math,struct,zipfile
from pathlib import Path
from collections import defaultdict,Counter
from godot_export import read_entry,require,xyz
from godot_detail_props import detail
from godot_lightmaps import rgb_png
from godot_light_styles import STATES

WIDTH=2048
def stage_detail_lighting(apk,destination):
    destination=Path(destination)
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    require(json.loads((destination/"map_details.json").read_text())["map_sha256"]==digest,"detail map mismatch")
    _,_,records=detail(data)
    off,length,_,_=struct.unpack_from("<4i",data,8+35*16)
    n=struct.unpack_from("<i",data,off)[0];raw=None
    for i in range(n):
        ident,flags,ver,start,size=struct.unpack_from("<IHHii",data,off+4+i*16)
        if ident==0x64706c68:
            require(flags==0 and ver==0 and off<=start and start+size<=off+length,"detail light lump")
            raw=data[start:start+size]
    require(raw is not None and len(raw)>=4,"HDR detail lights missing")
    n=struct.unpack_from("<i",raw)[0]
    require(len(raw)==4+n*5,"detail style stride")
    styles=[(raw[p+4],tuple(math.ldexp(v/255.,struct.unpack_from("<b",raw,p+3)[0]) for v in raw[p:p+3])) for p in range(4,len(raw),5)]
    require(len(records)<=WIDTH and all(r["type"]==1 for r in records),"detail layout")
    pixels=bytearray(WIDTH*len(STATES)*3);hist=Counter();changed=0
    for r in records:
        start,count=r["styles"],r["style_count"]
        require(not count or start+count<=len(styles),"detail style range")
        lights=styles[start:start+count]
        hist.update(s for s,_ in lights)
        require(all(s==0 or 32<=s<=36 for s,_ in lights),"unsupported detail style")
        base=[c**2.2 for c in r["rgb"]]
        values=[]
        for y,mask in enumerate(STATES):
            c=base.copy()
            for style,rgb in lights:
                if style==0 or mask&(1<<(style-32)):
                    for i in range(3):c[i]+=rgb[i]
            color=bytes(round(255*min(1.,max(0.,v))**(1/2.2)) for v in c)
            p=(y*WIDTH+r["id"])*3;pixels[p:p+3]=color
            values.append(color)
        changed+=len(set(values))>1
    require(changed>0,"detail lighting states identical")
    raw=(destination/"map_details.glb").read_bytes();size=struct.unpack_from("<I",raw,12)[0]
    doc=json.loads(raw[20:20+size]);binary=bytearray(raw[28+size:])
    groups=defaultdict(list)
    for r in records:groups[tuple(math.floor(v/12.) for v in xyz(r["origin"])[::2])].append(r["id"])
    require(len(groups)==len(doc["meshes"]),"detail group count")
    for mesh,(_,ids) in zip(doc["meshes"],sorted(groups.items())):
        p=mesh["primitives"][0];count=doc["accessors"][p["attributes"]["POSITION"]]["count"]
        require(count==len(ids)*6,"detail vertex count")
        b=b"".join(struct.pack("<2f",(i+.5)/WIDTH,.5) for i in ids for _ in range(6))
        binary.extend(b"\0"*(-len(binary)%4));start=len(binary);binary.extend(b)
        v=len(doc["bufferViews"]);doc["bufferViews"].append({"buffer":0,"byteOffset":start,"byteLength":len(b),"target":34962})
        a=len(doc["accessors"]);doc["accessors"].append({"bufferView":v,"componentType":5126,"count":count,"type":"VEC2"})
        p["attributes"]["TEXCOORD_1"]=a
    binary.extend(b"\0"*(-len(binary)%4));doc["buffers"][0]["byteLength"]=len(binary)
    j=json.dumps(doc,separators=(",",":")).encode();j+=b" "*(-len(j)%4)
    mesh=struct.pack("<4sII",b"glTF",2,28+len(j)+len(binary))+struct.pack("<I4s",len(j),b"JSON")+j+struct.pack("<I4s",len(binary),b"BIN\0")+binary
    image=rgb_png(WIDTH,len(STATES),pixels)
    report={"map_sha256":digest,"states":list(STATES),"records":len(records),"style_entries":n,"style_counts":dict(hist),"changed":changed,"width":WIDTH,"height":len(STATES)}
    for name,blob in (("map_details_lit.glb",mesh),("detail_light_styles.png",image),("detail_lighting.json",json.dumps(report,separators=(",",":")).encode())):
        p=destination/name
        if p.exists():require(p.read_bytes()==blob,"existing detail lighting differs")
        else:
            with p.open("xb") as f:f.write(blob)
    return report
