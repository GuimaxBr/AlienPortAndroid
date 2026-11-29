"""Read-only inventory of spawn-related entities in installed maps."""
import os
from pathlib import Path
import struct
import re
from collections import Counter
import unittest
import json

class NpcInventoryTest(unittest.TestCase):
    @unittest.skipUnless(os.name=="nt","local installation only")
    def test_spawn_classes(self):
        root=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop/reactivedrop/maps"
        if not root.is_dir():self.skipTest("game absent")
        result={}
        for name in ("rd-res1forestentrance.bsp","asi-jac1-landingbay_01.bsp"):
            path=root/name
            if not path.is_file():continue
            with path.open("rb") as f:
                h=f.read(1036)
                off,n,_,compressed=struct.unpack_from("<4i",h,8)
                if compressed or off<0 or n<0 or n>8*1024*1024 or off+n>path.stat().st_size:continue
                f.seek(off);raw=f.read(n).decode("utf-8","replace")
            counts=Counter();samples={}
            for block in re.findall(r"\{([^{}]*)\}",raw):
                fields=dict(re.findall(r'"([^"]*)"\s+"([^"]*)"',block))
                cls=fields.get("classname","")
                if any(k in cls for k in ("alien","spawner","spawn","drone","npc")):
                    counts[cls]+=1
                    samples.setdefault(cls,{k:v for k,v in fields.items() if k in ("classname","origin","angles","AlienClass","AlienType","alienclass","alientype","SpawnFlags","spawnflags","StartDisabled","MaxLiveAliens","NumAliens","targetname")})
            result[name]={"counts":counts,"examples":samples}
        print("LOCAL NPC INVENTORY:",json.dumps(result),flush=True)
