"""Add validated, allowlisted original WAVs from the private APK."""
import hashlib
import json
import zipfile
from pathlib import Path
from collect_preview_audio import valid_pcm

COUNTS={"marine":4,"drone":2,"shot":1,"reload":1,"attack":2,"death":1}

def stage_audio(apk,destination):
    from godot_export import read_entry,require
    destination=Path(destination)
    info=json.loads((destination/"map_info.json").read_text(encoding="utf-8"))
    folder=destination/"preview_audio"
    samples=[]
    with zipfile.ZipFile(apk) as z:
        data=read_entry(z,"assets/original_map.bsp",64*1024*1024)
        require(hashlib.sha256(data).hexdigest()==info["map_sha256"],"project map mismatch")
        for category,count in COUNTS.items():
            for i in range(count):
                name=f"{category}{i}.wav"
                try:raw=read_entry(z,"assets/preview_audio/"+name,512*1024)
                except KeyError:continue
                require(valid_pcm(raw),"invalid audio "+name)
                samples.append((category,name,raw))
    folder.mkdir(exist_ok=True)
    counts={k:0 for k in COUNTS}
    for category,name,raw in samples:
        output=folder/name
        if output.exists():
            require(output.stat().st_size==len(raw) and output.read_bytes()==raw,"existing audio differs: "+name)
        else:
            with output.open("xb") as stream:stream.write(raw)
        counts[category]+=1
    return {"counts":counts,"total":len(samples),"bytes":sum(len(s[2]) for s in samples)}
