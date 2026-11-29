"""Read-only local compatibility preflight for the official Steam installation.

Does not launch, copy, modify or distribute game files or inspect Steam accounts.
"""
from pathlib import Path
import argparse
import json
import os
from collections import Counter
from runtime_inventory import inventory

# Exact locations used by the original Windows client, not arbitrary basename matches.
CORE_MODULES = (
    "reactivedrop.exe", "bin/engine.dll", "bin/launcher.dll",
    "bin/filesystem_stdio.dll", "bin/inputsystem.dll", "bin/materialsystem.dll",
    "bin/shaderapidx9.dll", "bin/soundemittersystem.dll", "bin/steam_api.dll",
    "bin/studiorender.dll", "bin/tier0.dll", "bin/vphysics.dll", "bin/vstdlib.dll",
    "reactivedrop/bin/client.dll", "reactivedrop/bin/server.dll",
    "reactivedrop/bin/missionchooser.dll",
)

def core_layout(modules):
    records = {p.lower(): value for p, value in modules.items()}
    missing, invalid, incompatible = [], [], []
    for path in CORE_MODULES:
        record = records.get(path)
        if record is None:
            missing.append(path)
        elif "machine" not in record or "bits" not in record:
            invalid.append(path)
        elif record["machine"] != "x86" or record["bits"] != 32:
            incompatible.append(path)
    return {"missing": missing, "invalid_pe": invalid,
            "unexpected_architecture": incompatible,
            "expected_layout_complete": not (missing or invalid or incompatible)}


def inspect_install(game):
    game=Path(game).resolve()
    if not game.is_dir():raise ValueError("game directory absent")
    files=0;total=0;groups=Counter();exts=Counter();skipped=0
    for root,dirs,names in os.walk(game,followlinks=False):
        base=Path(root)
        def safe(p):
            try:return not p.is_symlink() and not getattr(p.lstat(),"st_file_attributes",0)&1024 and p.resolve().is_relative_to(game)
            except OSError:return False
        dirs[:]=[n for n in dirs if safe(base/n)]
        for name in names:
            p=base/name
            if not safe(p):skipped+=1;continue
            try:
                if not p.is_file():continue
                size=p.stat().st_size
            except OSError:skipped+=1;continue
            files+=1;total+=size
            rel=p.relative_to(game)
            groups[rel.parts[0] if len(rel.parts)>1 else "(root)"]+=size
            exts[p.suffix.lower() or "(none)"]+=size
            if files>250000:raise ValueError("inventory file limit")
    report=inventory(game)
    modules=report["modules"]
    names={Path(p).name.lower() for p,r in modules.items() if "machine" in r}
    required={"reactivedrop.exe","engine.dll","client.dll","server.dll","materialsystem.dll","shaderapidx9.dll","steam_api.dll"}
    return {"files":files,"bytes":total,"skipped":skipped,
            "core_layout":core_layout(modules),
            "dependency_report":report["dependency_report"],
            "largest_directories":dict(groups.most_common(10)),
            "largest_extensions":dict(exts.most_common(10)),
            "module_architectures":dict(Counter(r["machine"] for r in modules.values() if "machine" in r)),
            "missing_core_modules":sorted(required-names),
            "gameinfo_present":(game/"reactivedrop/gameinfo.txt").is_file(),
            "map_present":(game/"reactivedrop/maps/lobby.bsp").is_file(),
            "steam_api_imported_by":sorted(p for p,r in modules.items() if "steam_api.dll" in r.get("imports",[])+r.get("delay_imports",[])),
            "external_imports":report["outside_scanned_game_dirs"],
            "runtime_compatibility_verified":False}

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("game",type=Path)
    args=parser.parse_args()
    print(json.dumps(inspect_install(args.game),indent=2))
