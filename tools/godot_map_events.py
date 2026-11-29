"""Bounded BSP entity I/O export; private map metadata, no Source code."""
import hashlib
import json
import math
import re
import struct

DOORS={"asw_door","func_door","func_door_rotating","prop_door_rotating"}
TRIGGERS={"trigger_once","trigger_multiple"}
ATMOSPHERE={"env_fire","env_spark","asw_env_spark","info_particle_system","env_fog_controller","asw_ambient_generic","light_environment","env_projectedtexture","point_spotlight"}

def vector(value):
    try:
        v=tuple(float(x) for x in value.split())
        return v if len(v)==3 and all(math.isfinite(x) and abs(x)<=1e7 for x in v) else None
    except (ValueError,AttributeError):return None

def extract(data,extended=False):
    from godot_export import lump, xyz, require
    raw=bytes(lump(data,0,1)).decode("utf-8","replace")
    require(len(raw)<=16*1024*1024,"entity text budget")
    models=lump(data,14,48)
    entities=[];outputs=[];volumes=[];doors=[];panels=[];markers=[];objectives=[];spawners=[];environment=[];fog_volumes=[];color_corrections=[]
    fields=None;pending=None;pairs=[];index=-1
    for token in re.finditer(r'"([^"\r\n]{0,8192})"|([{}])',raw):
        if token.group(2)=="{":
            fields={};pairs=[];pending=None
        elif token.group(2)=="}":
            if fields is None:continue
            index+=1
            require(index<16384,"entity count budget")
            cls=fields.get("classname","")
            if cls:
                entities.append({"id":index,"cls":cls,"name":fields.get("targetname",""),"disabled":fields.get("StartDisabled")=="1"})
            for event,value in pairs:
                parts=value.split(chr(27) if chr(27) in value else ",")
                if len(parts)!=5 or not parts[0] or not parts[1]:continue
                try:delay=float(parts[3]);times=int(parts[4])
                except ValueError:continue
                if not math.isfinite(delay) or delay<0 or times< -1:continue
                require(len(outputs)<16384,"output count budget")
                outputs.append({"id":index,"event":event,"target":parts[0],"input":parts[1],"parameter":parts[2],"delay":delay,"times":times})
            if cls in DOORS:
                doors.append({"id":index,"cls":cls,"model":fields.get("model",""),"name":fields.get("targetname",""),"motion_keys":{k:fields[k] for k in ("origin","angles","movedir","speed","lip","wait","spawnflags","distance","slidedistance") if k in fields}})
            if extended:
                origin=vector(fields.get("origin","0 0 0"))
                if cls in ("asw_objective_triggered","asw_objective_escape"):
                    objectives.append({"id":index,"name":fields.get("targetname",""),"cls":cls,"title":fields.get("objectivetitle",fields.get("title",""))})
                if cls=="color_correction" and origin is not None:
                    color_corrections.append({"id":index,"name":fields.get("targetname",""),"position":xyz(origin),"keys":{k.lower():v for k,v in fields.items() if k.lower() not in ("classname","targetname","origin","hammerid")}})
                if cls in ATMOSPHERE and origin is not None:
                    environment.append({"id":index,"cls":cls,"name":fields.get("targetname",""),"position":xyz(origin),"keys":{k:v for k,v in fields.items() if k.lower() not in ("classname","targetname","origin","hammerid")}})
                if cls=="asw_marker" and origin is not None:
                    markers.append({"id":index,"name":fields.get("targetname",""),"position":xyz(origin)})
                if cls=="asw_spawner" and origin is not None:
                    spawners.append({"id":index,"name":fields.get("targetname",""),"position":xyz(origin),"alien_class":fields.get("AlienClass",fields.get("alienclass","")),"spawn_keys":{k:v for k,v in fields.items() if k.lower() not in ("classname","targetname","origin","angles","hammerid")}})
            panel=extended and cls in ("trigger_asw_button_area","trigger_asw_computer_area")
            fog=extended and cls=="fog_volume"
            if (cls in TRIGGERS or panel or fog) and not fields.get("parentname"):
                origin=vector(fields.get("origin","0 0 0"));angles=vector(fields.get("angles","0 0 0"))
                model=fields.get("model","")
                if origin is not None and angles is not None and sum(abs(x) for x in angles)<.001 and model.startswith("*"):
                    try:i=int(model[1:])
                    except ValueError:i=-1
                    if 0<i<len(models)//48:
                        b=struct.unpack_from("<6f",models,i*48)
                        if all(math.isfinite(x) and abs(x)<=1e7 for x in b) and all(b[j]<b[j+3] for j in range(3)):
                            a=xyz(tuple(b[j]+origin[j] for j in range(3)))
                            c=xyz(tuple(b[j+3]+origin[j] for j in range(3)))
                            record={"id":index,"min":[min(x,y) for x,y in zip(a,c)],"max":[max(x,y) for x,y in zip(a,c)]}
                            if panel:
                                record.update(name=fields.get("targetname",""),keys={k:v for k,v in fields.items() if k.lower() in ("hacklevel","locked","usearea","use_target","usetarget","panelprop","poweroff","startdisabled","origin","model","angles")})
                                panels.append(record)
                            elif fog:
                                record.update(keys={k.lower():v for k,v in fields.items() if k.lower() not in ("classname","hammerid","origin","angles","model")})
                                fog_volumes.append(record)
                            else:volumes.append(record)
            fields=None;pending=None
        elif fields is not None:
            value=token.group(1)
            if pending is None:pending=value
            else:
                if pending.startswith("On") and len(pairs)<256:pairs.append((pending,value))
                elif len(fields)<256:fields[pending]=value
                pending=None
    result={"map_sha256":hashlib.sha256(data).hexdigest(),"entities":entities,"outputs":outputs,"volumes":volumes,"doors":doors}
    if extended:result.update(panels=panels,markers=markers,objectives=objectives,spawners=spawners,environment=environment,fog_volumes=fog_volumes,color_corrections=color_corrections)
    return result

def stage_mission(apk,destination):
    import zipfile
    from pathlib import Path
    from godot_export import read_entry,require
    destination=Path(destination)
    info=json.loads((destination/"map_info.json").read_text(encoding="utf-8"))
    with zipfile.ZipFile(apk) as z:
        data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    require(info["map_sha256"]==hashlib.sha256(data).hexdigest(),"project map mismatch")
    output=destination/"mission_layout.json"
    report=extract(data,extended=True)
    result={k:report[k] for k in ("map_sha256","panels","markers","objectives","spawners")}
    if output.exists():
        require(json.loads(output.read_text(encoding="utf-8"))==json.loads(json.dumps(result)),"existing mission layout differs")
    else:
        with output.open("x",encoding="utf-8") as f:json.dump(result,f,ensure_ascii=True)
    return {k:len(result[k]) for k in ("panels","markers","objectives","spawners")}

def stage_environment(apk,destination):
    import zipfile
    from pathlib import Path
    from godot_export import read_entry,require
    destination=Path(destination)
    info=json.loads((destination/"map_info.json").read_text(encoding="utf-8"))
    with zipfile.ZipFile(apk) as z:
        data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    require(info["map_sha256"]==hashlib.sha256(data).hexdigest(),"project map mismatch")
    output=destination/"environment_layout.json"
    report=extract(data,extended=True)
    result={k:report[k] for k in ("map_sha256","environment")}
    if output.exists():
        require(json.loads(output.read_text(encoding="utf-8"))==json.loads(json.dumps(result)),"existing environment layout differs")
    else:
        with output.open("x",encoding="utf-8") as f:json.dump(result,f,ensure_ascii=True)
    return {"entities":len(result["environment"])}

def stage_events(apk,destination):
    import zipfile
    from pathlib import Path
    from godot_export import read_entry,require
    destination=Path(destination)
    info=json.loads((destination/"map_info.json").read_text(encoding="utf-8"))
    with zipfile.ZipFile(apk) as z:
        data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    require(info["map_sha256"]==hashlib.sha256(data).hexdigest(),"project map mismatch")
    output=destination/"map_events.json"
    if output.exists():return {"status":"existing, preserved"}
    events=extract(data)
    with output.open("x",encoding="utf-8") as stream:json.dump(events,stream,ensure_ascii=True)
    return {k:len(events[k]) for k in ("entities","outputs","volumes","doors")}

if __name__=="__main__":
    import argparse
    import os
    from pathlib import Path
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--personal-use",action="store_true",required=True)
    parser.parse_args()
    if os.environ.get("CI") or os.environ.get("GITHUB_ACTIONS"):parser.error("private assets not allowed in public CI")
    private=Path(__file__).resolve().parents[1]/".private-assets"
    print(json.dumps(stage_events(private/"AlienPort-personal.apk",private/"godot-preview")))

def stage_fog(apk,destination):
    import zipfile
    from pathlib import Path
    from godot_export import read_entry,require
    destination=Path(destination)
    info=json.loads((destination/"map_info.json").read_text(encoding="utf-8"))
    with zipfile.ZipFile(apk) as z:data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
    report=extract(data,extended=True)
    require(report["map_sha256"]==info["map_sha256"],"project map mismatch")
    controllers=[e for e in report["environment"] if e["cls"]=="env_fog_controller"]
    layout=json.loads(json.dumps({"map_sha256":report["map_sha256"],"controllers":controllers,"volumes":report["fog_volumes"]}))
    output=destination/"fog_layout.json"
    if output.exists():require(json.loads(output.read_text(encoding="utf-8"))==layout,"existing fog layout differs")
    else:
        with output.open("x",encoding="utf-8") as f:json.dump(layout,f,ensure_ascii=True)
    return {"controllers":len(controllers),"volumes":len(layout["volumes"])}
