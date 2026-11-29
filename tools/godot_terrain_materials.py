"""Preserve displacement vertex alpha and both original terrain textures."""
import hashlib,json,os,zipfile,io,struct
from pathlib import Path
from godot_export import Glb,world,lump,require,read_entry
from godot_lightmaps import Atlas
from godot_skeletal_export import reader
from godot_world_materials import resolve
from godot_prop_materials import png
from collect_preview_materials import normal,material_path
from vtf_tiles import decode_tile
def stage_terrain(apk,destination,game=None):
    destination=Path(destination)
    digest=json.loads((destination/"map_info.json").read_text())["map_sha256"]
    with zipfile.ZipFile(apk) as z:
        data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
        require(hashlib.sha256(data).hexdigest()==digest,"map mismatch")
        def tile(name):
            try:return read_entry(z,"assets/preview_materials/"+hashlib.sha256(name.encode()).hexdigest()+".rgba",64*64*4)
            except KeyError:return None
        groups,skipped=world(data,Atlas(data),vertex_alpha=True)
        g=Glb(tile);g.node("lit_world",g.mesh(groups,"lit_world"))
        mesh=g.bytes()
    # Confirm the exact position/UV/normal/lightmap streams of existing GLB.
    def streams(blob):
        size=struct.unpack_from("<I",blob,12)[0];doc=json.loads(blob[20:20+size])
        start=28+size;out={}
        for primitive in doc["meshes"][0]["primitives"]:
            mat=doc["materials"][primitive["material"]]["name"]
            out[mat]={}
            for name,i in primitive["attributes"].items():
                if name=="COLOR_0":continue
                bv=doc["bufferViews"][doc["accessors"][i]["bufferView"]]
                off=start+bv.get("byteOffset",0)
                out[mat][name]=hashlib.sha256(blob[off:off+bv["byteLength"]]).hexdigest()
        return out
    require(streams(mesh)==streams((destination/"lit_world.glb").read_bytes()),"terrain geometry changed")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    local=reader(game);embedded={}
    pak=bytes(lump(data,40,1))
    if pak:
        with zipfile.ZipFile(io.BytesIO(pak)) as z:
            for e in z.infolist()[:8192]:
                name=normal(e.filename)
                if name and name.startswith("materials/") and name.endswith((".vmt",".vtf")) and e.file_size<=16*1024*1024:embedded[name]=z.read(e)
    def read(p):return embedded.get(p) or local(p)
    folder=destination/"terrain_materials";folder.mkdir(exist_ok=True)
    rows=[]
    for name,verts in groups.items():
        mat=resolve(name,read)
        if not mat:continue
        shader,fields=mat
        if "$basetexture2" not in fields:continue
        row={"name":name,"shader":shader,"alpha_min":min(v[4] for v in verts),"alpha_max":max(v[4] for v in verts),"vertices":len(verts),"fields":fields}
        for label,key in (("base","$basetexture"),("base2","$basetexture2")):
            path=material_path(fields[key],".vtf")
            raw=read(path);require(raw,"terrain texture absent")
            w,h,rgba=decode_tile(raw,512,preserve_alpha=True,frame=0,preserve_aspect=True)
            file=hashlib.sha256(path.encode()).hexdigest()[:24]+".png";p=folder/file;blob=png(w,h,rgba)
            if p.exists():require(p.read_bytes()==blob,"existing terrain differs")
            else:
                with p.open("xb") as f:f.write(blob)
            row[label]=file
        rows.append(row)
    require(rows and any(r["alpha_max"]>r["alpha_min"] for r in rows),"terrain alpha missing")
    report={"map_sha256":digest,"geometry_verified":True,"materials":rows,"skipped_displacements":skipped,"glb_sha256":hashlib.sha256(mesh).hexdigest()}
    for name,blob in (("terrain_world.glb",mesh),("terrain_materials.json",json.dumps(report,separators=(",",":")).encode())):
        p=destination/name
        if p.exists():require(p.read_bytes()==blob,"existing terrain metadata differs")
        else:
            with p.open("xb") as f:f.write(blob)
    return report
