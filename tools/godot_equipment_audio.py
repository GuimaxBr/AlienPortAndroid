"""Private PDW sound lookup using the installed Source sound manifest."""
import json,hashlib,os,io,wave
from pathlib import Path
from godot_export import require
from godot_ambient_audio import aliases,valid_wave
from godot_skeletal_export import reader

def stage_equipment_audio(destination,game=None):
    destination=Path(destination)
    require((destination/"project.godot").is_file(),"existing project")
    if game is None:game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    read=reader(game,audio=True)
    lookup=aliases(read)
    sounds=lookup.get("asw_weapon_pdw.multishotfp",[]) or lookup.get("asw_weapon_pdw.multishot",[])
    folder=destination/"preview_audio";folder.mkdir(exist_ok=True)
    entries=[]
    for name in sounds[:4]:
        raw=read(name)
        if not valid_wave(raw) or len(raw)>1024*1024:continue
        with wave.open(io.BytesIO(raw),"rb") as f:duration=f.getnframes()/f.getframerate()
        if duration>3:continue
        p=folder/("pdw_shot"+str(len(entries))+".wav")
        if p.exists():require(p.read_bytes()==raw,"existing equipment sound differs")
        else:
            with p.open("xb") as f:f.write(raw)
        entries.append({"file":p.name,"source":name,"duration":duration,"sha256":hashlib.sha256(raw).hexdigest()})
    report={"pdw":entries,"missing":not entries}
    p=destination/"equipment_audio.json";raw=json.dumps(report,separators=(",",":")).encode()
    if p.exists():require(p.read_bytes()==raw,"existing equipment audio metadata differs")
    else:
        with p.open("xb") as f:f.write(raw)
    return report
