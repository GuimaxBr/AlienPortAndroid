"""Read-only PE import inventory for a locally installed Reactive Drop runtime.

Never loads or executes a binary. Results are triage, not ABI compatibility.
"""
import argparse
import json
import struct
from pathlib import Path

MACHINES={0x14c:"x86",0x8664:"x86_64",0xaa64:"arm64"}
MAX_FILE=128*1024*1024

def inspect_pe(data, allow_partial=False):
    def unpack(fmt,off):
        if off<0 or off+struct.calcsize(fmt)>len(data):raise ValueError("PE range")
        return struct.unpack_from(fmt,data,off)
    if len(data)<64 or data[:2]!=b"MZ":raise ValueError("DOS header")
    pe=unpack("<I",60)[0]
    if data[pe:pe+4]!=b"PE\0\0":raise ValueError("PE signature")
    machine,sections,_,_,_,optlen,_=unpack("<HHIIIHH",pe+4)
    opt=pe+24
    magic=unpack("<H",opt)[0]
    if magic not in (0x10b,0x20b) or sections>96:raise ValueError("PE layout")
    plus=magic==0x20b
    dirs=112 if plus else 96
    if optlen<dirs or opt+optlen+sections*40>len(data):raise ValueError("PE optional header")
    headers=unpack("<I",opt+60)[0]
    imagebase=unpack("<Q" if plus else "<I",opt+(24 if plus else 28))[0]
    count=min(unpack("<I",opt+dirs-4)[0],(optlen-dirs)//8)
    spans=[]
    for i in range(sections):
        pos=opt+optlen+i*40
        virtual_size,rva,raw_size,raw=unpack("<4I",pos+8)
        if raw+raw_size>len(data):raise ValueError("PE section")
        spans.append((rva,raw_size,raw))
    def address(rva,size=1):
        if 0<=rva<headers and rva+size<=min(headers,len(data)):return rva
        for base,length,raw in spans:
            if base<=rva and rva+size<=base+length:return raw+rva-base
        raise ValueError("PE RVA")
    def name(rva):
        off=address(rva);end=data.find(b"\0",off,min(len(data),off+512))
        if end<0:raise ValueError("PE import name")
        raw=data[off:end]
        if not raw or any(x<32 or x>=127 for x in raw):raise ValueError("PE import text")
        address(rva,len(raw)+1)
        return raw.decode("ascii").lower()
    def imports(index,stride,delay=False):
        if index>=count:return []
        rva,size=unpack("<II",opt+dirs+index*8)
        if not rva or not size:return []
        result=set()
        for i in range(min(size//stride,4096)):
            row=unpack("<"+("8I" if delay else "5I"),address(rva+i*stride,stride))
            if not any(row):return sorted(result)
            if delay:
                target=row[1] if row[0]&1 else row[1]-imagebase
            else:target=row[3]
            try:
                result.add(name(target))
            except ValueError as exc:
                raise ValueError(f"{exc} (directory {index}, descriptor {i}, name RVA {target:#x})") from exc
        raise ValueError("PE import descriptor limit or terminator")
    result={"machine":MACHINES.get(machine,hex(machine)),"bits":64 if plus else 32}
    errors={}
    for key,index,stride in (("imports",1,20),("delay_imports",13,32)):
        try:result[key]=imports(index,stride,index==13)
        except ValueError as exc:
            if not allow_partial:raise
            result[key]=[]
            errors[key]=str(exc)
    if errors:result["import_errors"]=errors
    return result

def dependency_report(records):
    """Static name matching only; does not simulate Windows DLL search order."""
    candidates={}
    for path in records:
        if path.lower().endswith(".dll"):
            candidates.setdefault(Path(path).name.lower(),[]).append(path)
    external={}; ambiguous={}; unusable={}; local_edges=0
    for path, record in sorted(records.items()):
        for name in sorted(set(record.get("imports",[])+record.get("delay_imports",[]))):
            matches=sorted(candidates.get(name,[]))
            if not matches:
                external.setdefault(name,[]).append(path)
                continue
            if len(matches)>1:ambiguous[name]=matches
            compatible=[p for p in matches if records[p].get("machine")==record.get("machine")
                        and records[p].get("bits")==record.get("bits")]
            if not compatible:
                unusable.setdefault(name,[]).append(path)
            else:local_edges+=1
    return {"scanned_binaries":len(records),
            "invalid_binaries":sorted(p for p,r in records.items() if "error" in r),
            "binary_errors":{p:r["error"] for p,r in sorted(records.items()) if "error" in r},
            "incomplete_import_tables":{p:r["import_errors"] for p,r in sorted(records.items()) if r.get("import_errors")},
            "architecture_counts":{m:sum(r.get("machine")==m for r in records.values())
                                   for m in sorted({r["machine"] for r in records.values() if "machine" in r})},
            "local_candidate_edges":local_edges,
            "external_by_importer":external,
            "ambiguous_local_names":ambiguous,
            "no_same_arch_candidate":unusable,
            "loader_resolution_verified":False}


def inventory(game):
    game=game.resolve()
    # Inspect only the known game/engine executable directories.
    roots=[game,game/"bin",game/"reactivedrop"/"bin",game/"swarm"/"bin"]
    wanted={"client.dll","server.dll","missionchooser.dll","engine.dll","launcher.dll",
            "tier0.dll","vstdlib.dll","filesystem_stdio.dll","materialsystem.dll","shaderapidx9.dll",
            "vphysics.dll","studiorender.dll","soundemittersystem.dll","inputsystem.dll",
            "steam_api.dll","reactivedrop.exe","swarm.exe"}
    all_records={}; total=0
    def safe(p):
        try:
            return (not p.is_symlink() and not getattr(p.lstat(),"st_file_attributes",0)&1024
                    and p.resolve().is_relative_to(game))
        except OSError:return False
    for root in roots:
        if not root.is_dir() or not safe(root):continue
        # Reject intermediate redirected directories as well.
        if any(not safe(p) for p in root.parents if p!=game and p.is_relative_to(game)):continue
        for f in sorted(root.iterdir()):
            if f.suffix.lower() not in (".dll",".exe") or not safe(f) or not f.is_file():continue
            if len(all_records)>=512:raise ValueError("binary inventory count limit")
            rel=f.relative_to(game).as_posix()
            try:
                size=f.stat().st_size
                if size>MAX_FILE:raise ValueError("file size")
                if total+size>512*1024*1024:raise ValueError("aggregate byte limit")
                total+=size
                all_records[rel]=inspect_pe(f.read_bytes(),allow_partial=True)
            except (OSError,ValueError,struct.error) as exc:all_records[rel]={"error":str(exc)}
    records={p:r for p,r in all_records.items() if Path(p).name.lower() in wanted}
    local_dlls={Path(p).name.lower() for p in all_records if p.lower().endswith(".dll")}
    external=sorted({n for r in records.values() for n in r.get("imports",[])+r.get("delay_imports",[]) if n not in local_dlls})
    return {"modules":records,"outside_scanned_game_dirs":external,
            "dependency_report":dependency_report(all_records),"android_abi_proven":False}

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument("game",type=Path);a=p.parse_args()
    if not a.game.is_dir():p.error("game directory not found")
    print(json.dumps(inventory(a.game),indent=2))
if __name__=="__main__":main()
