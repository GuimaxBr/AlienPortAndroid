"""Private VMT normal maps and three original BSP directional luxel planes.
Keeps the existing flat lightmap UV2 and packing; only the occupied bump
region is stored, with two-by-two atlas quadrants and a per-face valid mask.
"""
import hashlib,io,json,math,os,struct,zipfile
from pathlib import Path
from godot_export import read_entry,require,lump,world
from godot_lightmaps import Atlas,SIZE
from godot_light_styles import STATES
from godot_world_materials import resolve,flag,number
from godot_prop_materials import png
from godot_skeletal_export import reader
from collect_preview_materials import normal,material_path
from vtf_tiles import decode_tile

class DirectionalAtlas(Atlas):
    def __init__(self,data):
        super().__init__(data)
        self.bump=[]
    def face(self,faces,p,flags,texinfo,tex):
        tile=super().face(faces,p,flags,texinfo,tex)
        if tile is None or not flags&0x800:return tile
        src=self.samples
        if not self.valid(faces,p,flags,src):faces=self.hdr_faces;src=self.hdr
        styles=[v for v in faces[p+16:p+20] if v!=255]
        x,y,w,h,*_=tile
        off=struct.unpack_from("<i",faces,p+20)[0]
        plane=4*w*h
        require(styles and styles[0]==0 and all(32<=s<=36 for s in styles[1:]),"directional styles")
        require(off+len(styles)*4*plane<=len(src),"directional sample range")
        self.bump.append((x,y,w,h,styles,src,off,plane))
        return tile
    def dimensions(self):
        require(self.bump,"no directional faces")
        return max(x+w+1 for x,y,w,h,*_ in self.bump),max(y+h+1 for x,y,w,h,*_ in self.bump)
    def compose(self,mask):
        width,height=self.dimensions()
        stride=width*2
        pixels=bytearray(stride*height*2*4)
        for x,y,w,h,styles,src,off,plane in self.bump:
            offsets=[off+4*plane*i for i,s in enumerate(styles) if s==0 or mask&(1<<(s-32))]
            for basis in range(3):
                ox=(basis%2)*width;oy=(basis//2)*height
                for j in range(-1,h+1):
                    for i in range(-1,w+1):
                        index=4*(min(h-1,max(0,j))*w+min(w-1,max(0,i)))
                        rgb=[0.,0.,0.]
                        for start in offsets:
                            a=start+(basis+1)*plane+index
                            scale=math.ldexp(1/255.,struct.unpack_from("<b",src,a+3)[0])
                            for k in range(3):rgb[k]+=src[a+k]*scale
                        dst=4*((oy+y+j)*stride+ox+x+i)
                        pixels[dst:dst+4]=bytes([round(255*min(1,v)**(1/2.2)) for v in rgb]+[255])
        return pixels

def save(path,blob):
    if path.exists():require(path.read_bytes()==blob,"existing directional resource differs: "+path.name)
    else:
        with path.open("xb") as stream:stream.write(blob)

def stage_directional_lighting(apk,destination,game=None):
    destination=Path(destination)
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    require(json.loads((destination/"map_info.json").read_text())["map_sha256"]==digest,"map mismatch")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    local=reader(game);embedded={}
    with zipfile.ZipFile(io.BytesIO(bytes(lump(data,40,1)))) as z:
        for e in z.infolist()[:8192]:
            name=normal(e.filename)
            if name and name.startswith("materials/") and name.endswith((".vmt",".vtf")) and e.file_size<=16*1024*1024:embedded[name]=z.read(e)
    def read(path):return embedded.get(path) or local(path)
    folder=destination/"directional_materials";folder.mkdir(exist_ok=True)
    rows={};missing=[];textures={}
    def texture(path):
        if path in textures:return textures[path]
        raw=read(path)
        if not raw:return None
        try:w,h,rgba=decode_tile(raw,256,preserve_alpha=True,frame=0,preserve_aspect=True)
        except (ValueError,struct.error):return None
        name=hashlib.sha256(path.encode()).hexdigest()[:24]+".png"
        blob=png(w,h,rgba)
        save(folder/name,blob)
        info={"file":name,"size":[w,h],"format":struct.unpack_from("<i",raw,52)[0],"sha256":hashlib.sha256(blob).hexdigest()}
        textures[path]=info
        return info
    for category,filename,key in (("world","world_materials.json","surfaces"),("props","prop_materials.json","materials")):
        source=json.loads((destination/filename).read_text())
        require(source["map_sha256"]==digest,"material map mismatch")
        rows[category]=[]
        for row in source[key]:
            mat=resolve(row["name"],read)
            require(mat is not None,"unresolved VMT: "+row["name"])
            shader,fields=mat
            if not fields.get("$bumpmap") and not fields.get("$normalmap"):continue
            entry={"name":row["name"],"ssbump":flag(fields,"$ssbump"),"fields":{k:v for k,v in fields.items() if k.startswith(("$bump","$normal","$ssbump","$envmap","$phong","$selfillum"))}}
            for target,keys in (("normal",("$bumpmap","$normalmap")),("normal2",("$bumpmap2","$normalmap2"))):
                value=next((fields[k] for k in keys if fields.get(k)),"")
                if not value:continue
                path=material_path(value,".vtf")
                tex=texture(path) if path else None
                if tex is None:missing.append({"category":category,"name":row["name"],"field":target,"path":value})
                else:entry[target]=tex
            rows[category].append(entry)
    atlas=DirectionalAtlas(data);world(data,atlas)
    width,height=atlas.dimensions()
    require(width<=SIZE and height<=SIZE,"directional atlas bounds")
    entries=[]
    for mask in STATES:
        filename=f"directional_{mask}.png"
        raw=png(width*2,height*2,atlas.compose(mask))
        save(folder/filename,raw)
        entries.append({"mask":mask,"file":filename,"sha256":hashlib.sha256(raw).hexdigest()})
    report={"map_sha256":digest,"width":width,"height":height,"faces":len(atlas.bump),"switched_faces":sum(len(r[4])>1 for r in atlas.bump),"states":entries,"world":rows["world"],"props":rows["props"],"textures":len(textures),"missing":missing}
    save(destination/"directional_lighting.json",json.dumps(report,separators=(",",":")).encode())
    return {k:report[k] for k in ("width","height","faces","switched_faces","textures","missing")}
