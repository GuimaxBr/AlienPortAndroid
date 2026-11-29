"""Selected additional enemies from the private original installation."""
import os,re,struct
from pathlib import Path
from godot_skeletal_export import reader,build_actor
from collect_preview_materials import material_path,BASE,INCLUDE
from vtf_tiles import decode_tile

SPECS={
 "buzzer":("models/aliens/buzzer/buzzer",None,{"idle":"@idle","run":"@run"}),
 "parasite":("models/aliens/parasite/parasite",None,{"idle":"@Run","run":"@Run","attack":"@Jump_Attack","death":"@die"}),
 "boomer":("models/aliens/boomer/boomer",None,{"idle":"@idle","run":"@runN","death":"@diesimple"}),
 "mortar":("models/aliens/mortar/mortar",None,{"idle":"@spawn_idle","run":"@runN","attack":"@spit","hurt":"@flinch","death":"@dieragdoll"}),
 "harvester":("models/aliens/harvester/harvester",None,{"idle":"@runN","run":"@runN","death":"@diesimple"}),
 "shieldbug":("models/aliens/shieldbug/shieldbug",None,{"idle":"@Walk_E","run":"@Walk_E","attack":"@melee_attack1","hurt":"@flinch_forward","death":"@die_simple"})
}

def texture_reader(read):
    cache={}
    def resolve(name,visited):
        if not name or name in visited or len(visited)>=8:return None
        visited.add(name)
        raw=read(name)
        if raw is None or len(raw)>65536:return None
        body=re.sub(r"//[^\r\n]*","",raw.decode("utf-8","replace"))
        m=BASE.search(body)
        if m:
            raw=read(material_path(m.group(1),".vtf"))
            if raw:
                try:return decode_tile(raw)
                except (ValueError,struct.error):return None
        m=INCLUDE.search(body)
        return resolve(material_path(m.group(1),".vmt"),visited) if m else None
    def tile(name):
        if name not in cache:cache[name]=resolve(material_path(name,".vmt"),set())
        return cache[name]
    return tile

def stage_enemies(destination,game=None):
    destination=Path(destination)
    if not (destination/"project.godot").is_file():raise ValueError("existing Godot project required")
    if game is None:
        game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
    read=reader(game);tile=texture_reader(read);result=[]
    for name,spec in SPECS.items():
        output=destination/(name+"_skeletal.glb")
        if output.exists():
            result.append({"name":name,"status":"existing, preserved"});continue
        try:
            blob,report=build_actor(read,tile,name,spec)
            if not report["textured_materials"]:raise ValueError("no decoded materials")
        except (ValueError,struct.error,IndexError) as exc:
            result.append({"name":name,"status":"unsupported","reason":str(exc)});continue
        with output.open("xb") as f:f.write(blob)
        result.append(report)
    return result
