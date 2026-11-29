import sys
from pathlib import Path
import struct
import unittest
import math
import os
import json

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
import studio_animation as studio
from collect_preview_materials import parse_vpk, safe_file

def fixture():
    data=bytearray(820)
    data[:4]=b"IDST"
    struct.pack_into("<i",data,4,48)
    struct.pack_into("<2i",data,156,2,220)
    struct.pack_into("<2i",data,180,1,652)
    for i in range(2):
        p=220+i*216
        struct.pack_into("<2i",data,p,790+i*8-p,i-1)
        struct.pack_into("<3f4f",data,p+32,1 if i else 0,0,0,0,0,0,1)
        struct.pack_into("<3f",data,p+72,.5,.5,.5)
    data[790:795]=b"root\0";data[798:804]=b"child\0"
    struct.pack_into("<ifii",data,656,806-652,30.,0,4)
    struct.pack_into("<i",data,708,752-652)
    data[806:811]=b"walk\0"
    struct.pack_into("<BBh3hBB2h",data,752,1,4,0,6,0,0,2,4,2,6)
    return bytes(data)

class StudioAnimationTest(unittest.TestCase):
    def test_rle_hierarchy(self):
        d=fixture();b=studio.skeleton(d);c=studio.clips(d)[0]
        self.assertEqual([x["parent"] for x in b],[-1,0])
        self.assertEqual(c["name"],"walk")
        self.assertEqual(studio.sample(d,b,c,0)[1][0],(2,0,0))
        self.assertEqual(studio.sample(d,b,c,3)[1][0],(4,0,0))
        self.assertEqual(studio.global_pose(b,studio.sample(d,b,c,3))[1][0],(4,0,0))
        q=studio.euler_quat((0,0,math.pi/2))
        self.assertAlmostEqual(studio.rotate(q,(1,0,0))[1],1)
        with self.assertRaises(ValueError):studio.sample(d,b,c,4)
        self.assertEqual(studio.inventory(d)["sampled_clips"],1)
    @unittest.skipUnless(os.name=="nt","local installation only")
    def test_local_character_metadata_optional(self):
        game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
        root=game/"reactivedrop"
        if not root.is_dir():self.skipTest("original game absent")
        index={}
        for path in sorted(root.glob("*_dir.vpk"))[:32]:
            try:index.update(parse_vpk(path))
            except (ValueError,struct.error,OSError):continue
        names=sorted(n for n in index if n.endswith(".mdl") and ("/marine" in n or "/drone" in n))
        report={}
        for name in names[:20]:
            target,off,length,preload=index[name]
            try:
                p=safe_file(game,target)
                if not p or off+length>p.stat().st_size:continue
                with p.open("rb") as f:f.seek(off);data=preload+f.read(length)
                report[name]=studio.inventory(data)
            except (ValueError,struct.error,OSError) as exc:report[name]={"error":str(exc)}
        for name in ("models/swarm/marine/marine_anims.mdl","models/aliens/drone/drone.mdl"):
            if name not in index:continue
            path,off,length,preload=index[name]
            p=safe_file(game,path)
            if not p or off+length>p.stat().st_size:continue
            with p.open("rb") as f:f.seek(off);data=preload+f.read(length)
            bones=studio.skeleton(data)
            available=[]
            for clip in studio.clips(data):
                if not any(word in clip["name"].lower() for word in ("attack","fire","shoot","reload","death","die","idle","run","melee","flinch")):continue
                try:
                    for frame in (0,clip["frames"]//2,clip["frames"]-1):studio.sample(data,bones,clip,frame)
                    available.append({k:clip[k] for k in ("name","frames","fps","flags")})
                except (ValueError,struct.error):continue
            print("COMBAT CLIP INVENTORY:",name,json.dumps(available[:100]),flush=True)
        print("LOCAL STUDIO INVENTORY:",json.dumps(report),flush=True)
        if not names:self.skipTest("character model names unavailable")

    @unittest.skipUnless(os.name=="nt","local installation only")
    def test_local_enemy_species(self):
        game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
        if not (game/"reactivedrop").is_dir():self.skipTest("original game absent")
        from godot_skeletal_export import reader
        read=reader(game)
        names=set()
        for root in (game/"reactivedrop",game/"swarm"):
            for p in sorted(root.glob("*_dir.vpk"))[:32]:
                names.update(n for n in parse_vpk(p) if n.startswith("models/aliens/") and n.endswith(".mdl"))
        report={}
        for name in sorted(names)[:80]:
            if not read(name[:-4]+".vvd"):continue
            data=read(name)
            try:
                bones=studio.skeleton(data);selected=[]
                for clip in studio.clips(data):
                    if not any(w in clip["name"].lower() for w in ("idle","run","walk","attack","death","die","flinch","jump","spit")):continue
                    try:
                        for frame in (0,clip["frames"]//2,clip["frames"]-1):studio.sample(data,bones,clip,frame)
                        selected.append(clip["name"])
                    except (ValueError,struct.error):continue
                report[name]={"bones":len(bones),"clips":selected[:24]}
            except (ValueError,struct.error):continue
        self.assertTrue(report)
        print("ENEMY SPECIES INVENTORY:",json.dumps(report),flush=True)
        from tempfile import TemporaryDirectory
        from godot_enemy_export import stage_enemies
        with TemporaryDirectory() as tmp:
            dest=Path(tmp)
            (dest/"project.godot").write_text("config_version=5\n")
            results=stage_enemies(dest,game)
            for item in results:
                if item.get("status")=="unsupported":continue
                self.assertGreater(item["textured_materials"],0)
                self.assertLess(item["bytes"],16*1024*1024)
                self.assertTrue({"idle","run"}.issubset(item["clips"]))
                self.assertTrue((dest/(item["name"]+"_skeletal.glb")).is_file())
            self.assertGreaterEqual(sum("triangles" in x for x in results),2)
            print("ENEMY EXPORT:",json.dumps(results),flush=True)
        import re
        for root in (game/"reactivedrop",game/"swarm",game/"bin"):
            for p in sorted(root.glob("*.fgd"))[:20]:
                if not safe_file(game,p) or p.stat().st_size>2*1024*1024:continue
                body=p.read_text(encoding="utf-8",errors="replace")
                for m in re.finditer(r"(?i)AlienClass\s*\(choices\)[^\[\]]*\[([^\]]{1,4096})\]",body):
                    print("LOCAL ALIEN FGD:",p.name,m.group(1).replace("\n"," ").replace("\r"," "),flush=True)
