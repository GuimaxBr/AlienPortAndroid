"""Compose the five actual Forest Entrance power states using BSP RGBExp32 luxels.
Reuses original atlas packing; no world geometry or existing atlas overwritten.
"""
import hashlib,json,math,struct,zipfile
from pathlib import Path
from godot_export import read_entry,require,world
from godot_lightmaps import Atlas,SIZE,rgb_png

STATES=(9,8,12,14,30)
class StyleAtlas(Atlas):
    def __init__(self,data):
        super().__init__(data)
        self.changed=[]
        self.bump_faces=0
    def face(self,faces,p,flags,texinfo,tex):
        tile=super().face(faces,p,flags,texinfo,tex)
        if tile is None:return tile
        source=self.samples
        if not self.valid(faces,p,flags,source):faces=self.hdr_faces;source=self.hdr
        styles=list(v for v in faces[p+16:p+20] if v!=255)
        if len(styles)<=1:return tile
        require(styles[0]==0 and all(32<=v<=36 for v in styles[1:]),"unexpected switchable light style")
        x,y,w,h,*_=tile
        off=struct.unpack_from("<i",faces,p+20)[0]
        stride=4*w*h*(4 if flags&0x800 else 1)
        require(off+(len(styles)-1)*stride+w*h*4<=len(source),"style sample range")
        self.changed.append((x,y,w,h,styles,source,off,stride))
        self.bump_faces+=bool(flags&0x800)
        return tile
    def compose(self,mask):
        pixels=bytearray(self.pixels)
        for x,y,w,h,styles,src,off,stride in self.changed:
            offsets=[off+i*stride for i,s in enumerate(styles) if s==0 or mask&(1<<(s-32))]
            # Sum linear irradiance before the same display conversion used by existing atlas.
            for j in range(-1,h+1):
                for i in range(-1,w+1):
                    p=4*(min(h-1,max(0,j))*w+min(w-1,max(0,i)))
                    rgb=[0.,0.,0.]
                    for offset in offsets:
                        a=offset+p
                        exp=struct.unpack_from("<b",src,a+3)[0]
                        factor=math.ldexp(1/255.,exp)
                        for k in range(3):rgb[k]+=src[a+k]*factor
                    dst=3*((y+j)*SIZE+x+i)
                    pixels[dst:dst+3]=bytes(round(255*min(1,v)**(1/2.2)) for v in rgb)
        return pixels

def stage_light_styles(apk,destination):
    destination=Path(destination)
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    require(json.loads((destination/"map_info.json").read_text())["map_sha256"]==digest,"map mismatch")
    atlas=StyleAtlas(data);world(data,atlas)
    require(len(atlas.changed)==252,"unexpected switched face count")
    folder=destination/"light_styles";folder.mkdir(exist_ok=True)
    entries=[]
    for mask in STATES:
        raw=rgb_png(SIZE,SIZE,atlas.compose(mask))
        name=f"style_{mask}.png"
        path=folder/name
        if path.exists():require(path.read_bytes()==raw,"existing light state differs")
        else:
            with path.open("xb") as f:f.write(raw)
        entries.append({"mask":mask,"file":name,"sha256":hashlib.sha256(raw).hexdigest()})
    require(len(set(e["sha256"] for e in entries))==len(entries),"light states identical")
    report={"map_sha256":digest,"faces":len(atlas.changed),"bump_faces":atlas.bump_faces,"states":entries}
    path=destination/"light_styles.json";raw=json.dumps(report,separators=(",",":")).encode()
    if path.exists():require(path.read_bytes()==raw,"existing styles differ")
    else:
        with path.open("xb") as f:f.write(raw)
    return report
