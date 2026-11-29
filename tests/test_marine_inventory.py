"""Local diagnostic for original marine asset dependencies, with no asset export."""
import os
from pathlib import Path
import json
import struct
import sys
import unittest
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
from collect_preview_materials import parse_vpk,safe_file
from studio_animation import inventory,clips,table,integer,string,skeleton,sample,global_pose,attachments
from collect_preview_models import mdl_triangles
from collect_actor_preview import retarget_map,retarget_pose,skin_vertex

class MarineInventoryTest(unittest.TestCase):
    @unittest.skipUnless(os.name=="nt","local installation only")
    def test_marine_inventory(self):
        game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
        root=game/"reactivedrop"
        if not root.is_dir():self.skipTest("game absent")
        index={}
        for folder in (root,game/"swarm"):
            for path in sorted(folder.glob("*_dir.vpk"))[:32]:
                try:
                    for k,v in parse_vpk(path).items():index.setdefault(k,v)
                except (ValueError,struct.error,OSError):continue
        names=sorted(n for n in index if n.endswith(".mdl") and "marine" in n and not any(s in n for s in ("gib","ragdoll","helmet","weapon","portrait")))
        report={}
        for name in names[:40]:
            target,off,length,preload=index[name]
            try:
                p=safe_file(game,target)
                if not p or off+length>p.stat().st_size:continue
                with p.open("rb") as f:f.seek(off);data=preload+f.read(length)
                item=inventory(data)
                n,off=struct.unpack_from("<2i",data,336)
                # mstudioincludemodel_t: relative label and filename offsets.
                table(data,off,n,8,256)
                item["includes"]=[string(data,off+j*8+integer(data,off+j*8+4)) for j in range(n)]
                item["movement_clips"]=[c["name"] for c in clips(data) if any(k in c["name"].lower() for k in ("idle","walk","run"))][:20]
                item["mesh_files"]=[k for k in index if k.startswith(name[:-4]+".") and k.endswith((".vvd",".vtx"))]
                report[name]=item
            except (ValueError,struct.error,OSError) as exc:report[name]={"error":str(exc)}
        print("LOCAL MARINE INVENTORY:",json.dumps(report),flush=True)
        def read(name):
            if name not in index:return None
            target,off,length,preload=index[name]
            p=safe_file(game,target)
            if not p or off+length>p.stat().st_size:return None
            with p.open("rb") as f:f.seek(off);return preload+f.read(length)
        base="models/swarm/marine/marine"
        mdl,vvd,vtx,anim=(read(base+s) for s in (".mdl",".vvd",".vtx","_anims.mdl"))
        if all(x is not None for x in (mdl,vvd,vtx,anim)):
            bones,source=skeleton(mdl),skeleton(anim)
            mapping=retarget_map(bones,source)
            mesh=mdl_triangles(mdl,vvd,vtx,lod_level=2,textured=True,weighted=True)
            def bounds(points):
                return [[round(min(p[a] for p in points),2) for a in range(3)],[round(max(p[a] for p in points),2) for a in range(3)]]
            info={"mesh":bounds([m[0] for m in mesh]),"roots":[(b["name"],b["pos"],b["quat"],mapping[i]) for i,b in enumerate(bones) if b["parent"]<0]}
            for clip in clips(anim):
                if clip["name"].lower() not in ("a_runn","@idle_angry","a_idle"):continue
                try:
                    pose=sample(anim,source,clip,0)
                    local=retarget_pose(bones,source,mapping,pose)
                    retarget=global_pose(bones,local)
                    direct=global_pose(bones,[pose[i] if i>=0 else (b["pos"],b["quat"]) for b,i in zip(bones,mapping)])
                    info[clip["name"]]={"retarget":bounds([skin_vertex(m[0],m[3],bones,retarget) for m in mesh]),
                        "direct":bounds([skin_vertex(m[0],m[3],bones,direct) for m in mesh]),
                        "root_source":[(source[i]["name"],source[i]["pos"],source[i]["quat"],pose[i]) for i in range(len(source)) if source[i]["parent"]<0]}
                except (ValueError,struct.error) as exc:info[clip["name"]]={"error":str(exc)}
            print("LOCAL MARINE POSE:",json.dumps(info),flush=True)
            model="models/weapons/assaultrifle/assaultrifle"
            gun,vertices,indices=(read(model+s) for s in (".mdl",".vvd",".vtx"))
            if all(x is not None for x in (gun,vertices,indices)):
                gunbones=skeleton(gun)
                gunmesh=mdl_triangles(gun,vertices,indices,lod_level=2,textured=True)
                def names_of(data,bones):
                    return {k:bones[v["bone"]]["name"] for k,v in attachments(data,bones).items()}
                print("RIFLE MOUNT INVENTORY:",json.dumps({"marine_bones":[b["name"] for b in bones if any(k in b["name"].lower() for k in ("hand","weapon","gun"))],"weapon_bones":[{"name":b["name"],"parent":b["parent"],"pos":b["pos"]} for b in gunbones],"marine_sockets":{k:v for k,v in attachments(mdl,bones).items() if any(w in k.lower() for w in ("weapon","hand","gun","rh"))}}),flush=True)
                print("LOCAL ATTACHMENTS:",json.dumps({"marine":names_of(mdl,bones),"included":names_of(anim,source),"weapon":names_of(gun,gunbones),"weapon_triangles":len(gunmesh)//3,"weapon_bounds":bounds([m[0] for m in gunmesh])}),flush=True)
        if not names:self.skipTest("marine model names unavailable")
        from godot_rifle_export import build_rifle
        blob,rifle=build_rifle(game)
        self.assertEqual(rifle["triangles"],5806)
        self.assertGreater(rifle["textured_materials"],0)
        self.assertEqual(blob[:4],b"glTF")
        self.assertEqual(rifle["muzzle_local_m"],[0,0,-.5])
        self.assertTrue(all(abs(v)<3 for b in rifle["bounds_m"] for v in b))
        print("LOCAL RIFLE GLB:",json.dumps(rifle),flush=True)

        mounted,info=build_rifle(game,hand_local=True)
        self.assertEqual(info["triangles"],5806)
        self.assertEqual(info["hand_bone"].lower(),"valvebiped.bip01_r_hand")
        self.assertFalse(info["grip_approximate"])
        self.assertLess(info["roundtrip_error"],.001)
        length=struct.unpack_from("<I",mounted,12)[0]
        doc=json.loads(mounted[20:20+length])
        markers={n["name"]:n["translation"] for n in doc["nodes"] if n["name"].startswith("Muzzle")}
        self.assertEqual(set(markers),{"MuzzleSocket","MuzzleForward"})
        self.assertAlmostEqual(sum((x-y)**2 for x,y in zip(markers["MuzzleSocket"],markers["MuzzleForward"])),.01,places=5)
        print("RIFLE HAND EXPORT:",json.dumps(info),flush=True)
