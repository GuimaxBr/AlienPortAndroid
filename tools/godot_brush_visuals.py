"""Private visual meshes for authored breakable brush submodels."""
import hashlib,io,json,os,struct,zipfile
from pathlib import Path
from godot_export import Glb,lump,read_entry,require,world
from godot_map_audit import rows
from godot_world_materials import collect
from collect_preview_materials import normal
from godot_skeletal_export import reader

class BrushGlb(Glb):
    def __init__(self,read):
        super().__init__(lambda _:None)
        self.read=read
        self.report=[]
    def material(self,name):
        if name in self.materials:return self.materials[name]
        rows,images,missing=collect([name],self.read)
        row=rows[0]
        pbr={"metallicFactor":0,"roughnessFactor":.2,"baseColorFactor":[1,1,1,1]}
        tex=row.get("base")
        if tex:
            image=self.add("images",{"bufferView":self.view(images[tex]),"mimeType":"image/png"})
            pbr["baseColorTexture"]={"index":self.add("textures",{"source":image,"sampler":0})}
        else:pbr["baseColorFactor"]=[.65,.78,.84,.3]
        if row.get("opacity",1)<1:pbr["baseColorFactor"][3]=row["opacity"]
        # Source glass refraction/envmaps not implemented in this preview.
        mat={"name":name,"pbrMetallicRoughness":pbr,"doubleSided":True,"alphaMode":"BLEND"}
        if row.get("cutout") and not row.get("translucent"):
            mat.update(alphaMode="MASK",alphaCutoff=row["cutoff"])
        if row.get("shader")=="unlitgeneric":mat["extensions"]={"KHR_materials_unlit":{}};self.doc["extensionsUsed"]=["KHR_materials_unlit"]
        self.report.append({"name":name,"resolved":not missing,"texture":bool(tex),"properties":row})
        self.materials[name]=self.add("materials",mat)
        return self.materials[name]

def stage_brush_visuals(apk,destination,game=None):
    destination=Path(destination)
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    require(json.loads((destination/"map_info.json").read_text(encoding="utf-8"))["map_sha256"]==digest,"map mismatch")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    local=reader(game);embedded={}
    pak=bytes(lump(data,40,1))
    if pak:
        with zipfile.ZipFile(io.BytesIO(pak)) as z:
            for e in z.infolist()[:8192]:
                name=normal(e.filename)
                if name and name.startswith("materials/") and name.endswith((".vmt",".vtf")) and e.file_size<=8*1024*1024:
                    embedded[name]=z.read(e)
    g=BrushGlb(lambda p:embedded.get(p) or local(p))
    found=[]
    for eid,(row,_) in enumerate(rows(data)):
        if row.get("classname")!="func_breakable" or not row.get("model","").startswith("*"):continue
        index=int(row["model"][1:])
        groups,skipped=world(data,model_index=index)
        require(skipped==0,"breakable displacement")
        mesh=g.mesh(groups,"breakable_"+str(eid))
        g.node("breakable_"+str(eid),mesh,entity_id=eid)
        found.append({"id":eid,"model":index,"triangles":sum(len(v)//3 for v in groups.values()),"materials":list(groups)})
    require(found,"no breakable brush visuals")
    blob=g.bytes()
    report={"map_sha256":digest,"entities":found,"materials":g.report,"glb_sha256":hashlib.sha256(blob).hexdigest()}
    output=destination/"brush_visuals.glb";meta=destination/"brush_visuals.json"
    if output.exists():require(output.read_bytes()==blob,"existing brush visual differs")
    else:
        with output.open("xb") as f:f.write(blob)
    if meta.exists():require(json.loads(meta.read_text(encoding="utf-8"))==report,"existing brush visual metadata differs")
    else:
        with meta.open("x",encoding="utf-8") as f:json.dump(report,f)
    return report
