"""Recover original Source RGB color-correction tables for private Godot use."""
import hashlib
import io
import json
import os
import zipfile
from pathlib import Path
from collect_preview_materials import normal
from godot_export import read_entry,require,lump
from godot_map_events import extract
from godot_skeletal_export import reader
from godot_lightmaps import rgb_png

SIZE=32

def convert_lut(raw):
    require(len(raw)==SIZE**3*3,"unsupported Source color LUT size")
    # Each blue slice stores green rows and red columns, red fastest.
    # Store slices vertically, losslessly, for runtime ImageTexture3D creation.
    return rgb_png(SIZE,SIZE*SIZE,raw)

def stage_color_correction(apk,destination,game=None):
    destination=Path(destination)
    info=json.loads((destination/"map_info.json").read_text(encoding="utf-8"))
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    digest=hashlib.sha256(data).hexdigest()
    require(digest==info["map_sha256"],"project map mismatch")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    local=reader(game,color_luts=True)
    embedded={}
    pak=bytes(lump(data,40,1))
    if pak:
        with zipfile.ZipFile(io.BytesIO(pak)) as z:
            for entry in z.infolist()[:8192]:
                name=normal(entry.filename)
                if name and name.endswith(".raw") and entry.file_size==SIZE**3*3:
                    embedded[name]=z.read(entry)
    report=extract(data,extended=True)
    rows=[];missing=[];files={}
    for e in report["color_corrections"][:32]:
        keys=e["keys"]
        name=normal(keys.get("filename",""))
        if not name or not name.endswith(".raw"):
            missing.append({"name":e["name"],"file":keys.get("filename","")});continue
        paths=list(dict.fromkeys([name,"materials/"+name] if not name.startswith("materials/") else [name]))
        raw=next((blob for p in paths if (blob:=embedded.get(p) or local(p)) is not None and len(blob)==SIZE**3*3),None)
        if raw is None:
            missing.append({"name":e["name"],"file":name});continue
        filename=hashlib.sha256(raw).hexdigest()[:24]+".png"
        files[filename]=convert_lut(raw)
        rows.append(dict(e,file=filename))
    folder=destination/"color_luts";folder.mkdir(exist_ok=True)
    for name,blob in files.items():
        p=folder/name
        if p.exists():require(p.read_bytes()==blob,"existing LUT differs")
        else:
            with p.open("xb") as f:f.write(blob)
    layout=json.loads(json.dumps({"map_sha256":digest,"controllers":rows,"size":SIZE}))
    output=destination/"color_layout.json"
    if output.exists():require(json.loads(output.read_text(encoding="utf-8"))==layout,"existing color layout differs")
    else:
        with output.open("x",encoding="utf-8") as f:json.dump(layout,f,ensure_ascii=True)
    return {"entities":len(report["color_corrections"]),"resolved":len(rows),"files":len(files),"missing":missing,"controllers":[{"name":r["name"],"keys":r["keys"]} for r in rows],"particles":[e for e in report["environment"] if e["cls"]=="info_particle_system"]}
