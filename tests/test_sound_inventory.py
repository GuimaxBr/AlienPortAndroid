"""Optional inventory of locally installed movement sounds."""
import os
from pathlib import Path
import sys
import unittest
import struct
import json
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
from collect_preview_materials import parse_vpk

class SoundInventoryTest(unittest.TestCase):
    @unittest.skipUnless(os.name=="nt","local installation only")
    def test_movement_sound_inventory(self):
        game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
        if not (game/"reactivedrop").is_dir():self.skipTest("game absent")
        names=set();models=set()
        for folder in (game/"reactivedrop",game/"swarm",game/"platform"):
            for p in sorted(folder.glob("*_dir.vpk"))[:32]:
                try:
                    entries=parse_vpk(p,audio=True);names.update(entries);models.update(n for n in entries if n.endswith('.mdl'))
                except (ValueError,struct.error,OSError):continue
        for folder in (game/"reactivedrop",game/"swarm",game/"platform"):
            base=folder/"sound"
            if base.is_dir():
                for i,p in enumerate(base.rglob("*.wav")):
                    if i>=30000:break
                    if p.is_file() and p.resolve().is_relative_to(base.resolve()):names.add(p.relative_to(folder).as_posix().lower())
        matches=sorted(n for n in names if n.startswith("sound/") and ("footstep" in n or "/foot" in n or "/step" in n))
        print("LOCAL SOUND INVENTORY:",json.dumps({"count":len(matches),"matches":matches[:180],"other_examples":sorted(n for n in names if n.startswith("sound/"))[:40]}),flush=True)

        print("LOCAL COMBAT ASSETS:",json.dumps({"sounds":sorted(n for n in names if n.startswith("sound/") and ("rifle" in n or ("drone" in n and any(k in n for k in ("attack","pain","death")))))[:100],"models":sorted(n for n in models if "rifle" in n)[:60]}),flush=True)
