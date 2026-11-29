"""Offline triage of user-provided Wine/Winlator game startup logs.
Does not launch programs, collect device logs, install components or change settings.
Outputs categories and line numbers only, not raw log lines (which may contain secrets).
"""
import argparse
import json
import re
from pathlib import Path

MAX_BYTES=2*1024*1024
RULES=(
    ("missing_module", r"err:module:(?:import_dll|loader_init).*?(?:not found|failed)|status_dll_not_found|c0000135"),
    ("architecture", r"bad exe format|wrong elf class|exec format error|c000007b|unsupported architecture"),
    ("graphics", r"(?:err:(?:d3d\w*|wined3d|vulkan|dxgi):|failed to create (?:d3d|direct3d|vulkan|graphics|opengl)|d3derr_notavailable|vk_error_(?:initialization_failed|incompatible_driver))"),
    ("steam", r"steamapi_init.*(?:fail|false)|steam api.*(?:fail|not initialized)|steam must be running|steam is not running"),
    ("memory", r"out of memory|cannot allocate memory|std::bad_alloc|e_outofmemory|c0000017"),
    ("storage", r"no space left on device|disk full|enospc"),
    ("audio", r"err:(?:dsound|pulse|alsa|mmdevapi):|failed to initialize audio"),
    ("exception", r"unhandled (?:page fault|exception)|access violation|c0000005|segmentation fault"),
)
RULES=tuple((name,re.compile(pattern,re.I)) for name,pattern in RULES)

def classify(text):
    if len(text.encode("utf-8",errors="replace"))>MAX_BYTES:
        raise ValueError("log exceeds 2 MiB limit")
    hits={}
    for number,line in enumerate(text.splitlines(),1):
        for name,pattern in RULES:
            if pattern.search(line):
                item=hits.setdefault(name,{"count":0,"first_lines":[]})
                item["count"]+=1
                if len(item["first_lines"])<10:item["first_lines"].append(number)
    return {"categories":hits,"lines":len(text.splitlines()),
            "status":"signals_detected" if hits else "no_recognized_signals",
            "runtime_verified":False,
            "note":"Signals are hypotheses, not proof of root cause; warnings may be nonfatal."}

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log",type=Path,help="Explicitly supplied plain-text log")
    args=parser.parse_args()
    with args.log.open("rb") as f:data=f.read(MAX_BYTES+1)
    if len(data)>MAX_BYTES:parser.error("log exceeds 2 MiB limit")
    print(json.dumps(classify(data.decode("utf-8",errors="replace")),indent=2))

if __name__=="__main__":main()
