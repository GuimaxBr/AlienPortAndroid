"""Recover authored light entities, style inventory and spotlight/sky textures."""
import hashlib,io,json,os,struct,zipfile
from collections import Counter
from pathlib import Path
from godot_export import read_entry,require,lump,xyz,world
from godot_lightmaps import Atlas
from godot_map_audit import rows
from godot_skeletal_export import reader
from godot_world_materials import resolve,rgba_png
from collect_preview_materials import material_path,normal
from vtf_tiles import decode_tile

CLASSES={"light","light_spot","light_environment","point_spotlight","env_projectedtexture","env_tonemap_controller"}
class StyleInventory(Atlas):
    def __init__(self,data):
        super().__init__(data);self.styles=Counter();self.combos=Counter()
    def face(self,faces,p,flags,ti,tex):
        tile=super().face(faces,p,flags,ti,tex)
        if tile:
            if not self.valid(faces,p,flags,self.samples):faces=self.hdr_faces
            styles=tuple(x for x in faces[p+16:p+20] if x!=255)
            self.styles.update(styles);self.combos[",".join(map(str,styles))]+=1
        return tile

def stage_map_lights(apk,destination,game=None):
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
                if name and name.startswith("materials/") and name.endswith((".vmt",".vtf")) and e.file_size<=16*1024*1024:
                    embedded[name]=z.read(e)
    def read(p):return embedded.get(p) or local(p)
    entities=[];sky=""
    for i,(r,_) in enumerate(rows(data)):
        cls=r.get("classname")
        if cls=="worldspawn":sky=r.get("skyname","")
        if cls not in CLASSES:continue
        origin=tuple(float(v) for v in r.get("origin","0 0 0").split())
        entities.append({"id":i,"cls":cls,"name":r.get("targetname",""),"position":xyz(origin),"keys":{k.lower():v for k,v in r.items() if k.lower() not in ("classname","origin","targetname","hammerid")}})
    atlas=StyleInventory(data);world(data,atlas)
    folder=destination/"map_light_textures";folder.mkdir(exist_ok=True)
    textures={};missing=[]
    names={"beam":"sprites/glow_test02","halo":"sprites/light_glow03"}
    if sky:
        for face in ("rt","lf","up","dn","ft","bk"):names["sky_"+face]="skybox/"+sky+face
    for e in entities:
        if e["cls"]=="env_projectedtexture":
            name=e["keys"].get("texturename","")
            if name:names["projected_"+str(e["id"])]=name
    for label,name in names.items():
        material=resolve(name,read)
        path=material_path(material[1].get("$basetexture",""),".vtf") if material else material_path(name,".vtf")
        raw=read(path) if path else None
        if raw:
            try:
                image=rgba_png(decode_tile(raw,256,preserve_alpha=True))
            except (ValueError,struct.error):image=None
            if image:
                p=folder/(label+".png")
                if p.exists():require(p.read_bytes()==image,"existing light texture differs")
                else:
                    with p.open("xb") as f:f.write(image)
                textures[label]={"file":p.name,"source":path,"shader":material[0] if material else "direct"}
                continue
        missing.append({"label":label,"name":name,"path":path})
    report=json.loads(json.dumps({"map_sha256":digest,"entities":entities,"styles":dict(atlas.styles),"style_combos":dict(atlas.combos),"skyname":sky,"textures":textures,"missing":missing}))
    p=destination/"map_light_layout.json";blob=json.dumps(report,separators=(",",":")).encode()
    if p.exists():require(p.read_bytes()==blob,"existing map light layout differs")
    else:
        with p.open("xb") as f:f.write(blob)
    return {"classes":dict(Counter(r["cls"] for r in entities)),"styles":dict(atlas.styles),"style_combos":dict(atlas.combos),"textures":textures,"missing":missing}
