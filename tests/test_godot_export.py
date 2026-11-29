import sys
import hashlib
import json
import math
import struct
import tempfile
import unittest
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from godot_export import Glb, pose_matrix, xyz, props, convert, world
from collect_preview_models import transform

class GodotExportTest(unittest.TestCase):
    def test_coordinates(self):
        self.assertEqual(xyz((10,20,30)),(.254,.762,-.508))
        pose=(100,200,300,15,90,20)
        mat=pose_matrix(pose)
        p=xyz((10,20,30))
        target=xyz(transform((10,20,30),pose))
        for k in range(3):
            actual=sum(mat[4*j+k]*p[j] for j in range(3))+mat[12+k]
            self.assertAlmostEqual(actual,target[k],places=6)

    def test_glb_and_ids(self):
        g=Glb(lambda _: bytes([255,0,0,255])*4096)
        mesh=g.mesh({"test":[((0,0,0),0,0),((1,0,0),1,0),((0,1,0),0,1)]},"world")
        g.node("entity_12",mesh,entity_id=12)
        blob=g.bytes()
        magic,version,total=struct.unpack_from("<4sII",blob)
        self.assertEqual((magic,version,total),(b"glTF",2,len(blob)))
        length,kind=struct.unpack_from("<I4s",blob,12)
        self.assertEqual(kind,b"JSON")
        doc=json.loads(blob[20:20+length])
        self.assertEqual(doc["nodes"][0]["extras"]["bsp_entity_id"],12)
        n,kind=struct.unpack_from("<I4s",blob,20+length)
        self.assertEqual((kind,n),(b"BIN\0",doc["buffers"][0]["byteLength"]))
        self.assertTrue(all(v["byteOffset"]%4==0 for v in doc["bufferViews"]))
        self.assertEqual(doc["images"][0]["mimeType"],"image/png")

    def test_lightmap_decode_and_uv(self):
        from godot_lightmaps import decode,Atlas,SIZE
        self.assertEqual(decode(0,127),0)
        self.assertEqual(decode(255,0),255)
        self.assertGreater(decode(255,-1),180)
        tile=(10,20,4,5,0,0,(1,0,0,0,0,1,0,0))
        self.assertEqual(Atlas.uv(tile,(-10,99,0)),(10.5/SIZE,24.5/SIZE))
        self.assertEqual(Atlas.uv(None,(0,0,0)),(1.5/SIZE,1.5/SIZE))

    def test_local_apk_conversion(self):
        apk=ROOT/".private-assets/AlienPort-personal.apk"
        if not apk.is_file():self.skipTest("private preview APK absent")
        with tempfile.TemporaryDirectory() as folder:
            target=Path(folder)/"preview"
            info=convert(apk,target)
            self.assertGreater(info["world_triangles"],0)
            self.assertGreater(info["props"],0)
            self.assertFalse(info["godot_execution_verified"])
            if info["map_sha256"]=="24e9660643a1142542778850345f27f352413978695ce931624469a072da9ec6":
                self.assertEqual(info["world_triangles"],11942)
                self.assertEqual(info["skipped_displacement_faces"],0)
                self.assertEqual(info["props"],329)
                self.assertEqual(info["linked_entities"],29)
                self.assertEqual(info["unique_prop_triangles"],154716)
                self.assertEqual({a["name"]:a["triangles_source"] for a in info["actors"]},{"marine":17601,"drone":7444})
                self.assertTrue(all(a["animation_exported"] for a in info["actors"]))
                self.assertTrue((target/"marine.glb").is_file())
                self.assertTrue((target/"drone.glb").is_file())
                for actor in info["actors"]:
                    file=target/(actor["name"]+".glb")
                    raw=file.read_bytes()
                    length=struct.unpack_from("<I",raw,12)[0]
                    doc=json.loads(raw[20:20+length])
                    frames=actor["run_samples"]
                    self.assertEqual(len(doc["animations"]),2)
                    self.assertEqual({a["name"] for a in doc["animations"]},{"run","idle"})
                    self.assertTrue(all(len(p["targets"])==frames for p in doc["meshes"][0]["primitives"]))
                    self.assertEqual(doc["accessors"][doc["animations"][0]["samplers"][0]["output"]]["count"],(frames+1)*frames)
                from godot_actor_export import stage_actors
                (target/"marine.glb").unlink()
                drone_hash=hashlib.sha256((target/"drone.glb").read_bytes()).digest()
                report=stage_actors(apk,target)
                self.assertTrue(report[0]["animation_exported"])
                self.assertEqual(report[1]["status"],"existing, preserved")
                self.assertEqual(hashlib.sha256((target/"drone.glb").read_bytes()).digest(),drone_hash)
                self.assertEqual(info["map_events"]["outputs"],61)
                self.assertEqual(info["map_events"]["volumes"],8)
                self.assertEqual(info["map_events"]["doors"],10)
                event_file=target/"map_events.json"
                events=json.loads(event_file.read_text(encoding="utf-8"))
                self.assertEqual(events["map_sha256"],info["map_sha256"])
                ids={e["id"] for e in events["entities"]}
                self.assertTrue(all(o["id"] in ids for o in events["outputs"]))
                self.assertTrue(all(d["id"] in ids for d in events["doors"]))
                from godot_map_events import stage_events
                before=event_file.read_bytes()
                self.assertEqual(stage_events(apk,target)["status"],"existing, preserved")
                self.assertEqual(event_file.read_bytes(),before)
                event_file.unlink()
                self.assertEqual(stage_events(apk,target)["outputs"],61)
                self.assertEqual(event_file.read_bytes(),before)
                lm=info["lightmaps"]
                self.assertEqual(lm["map_sha256"],info["map_sha256"])
                self.assertEqual(lm["triangles"],11942)
                self.assertEqual(lm["skipped_displacements"],0)
                self.assertGreater(lm["faces"]["ldr"]+lm["faces"]["hdr"],0)
                self.assertEqual(lm["faces"]["overflow"],0)
                model=(target/"lit_world.glb").read_bytes()
                size=struct.unpack_from("<I",model,12)[0]
                doc=json.loads(model[20:20+size])
                for primitive in doc["meshes"][0]["primitives"]:
                    attrs=primitive["attributes"]
                    a=doc["accessors"][attrs["TEXCOORD_1"]]
                    self.assertEqual(a["count"],doc["accessors"][attrs["POSITION"]]["count"])
                    view=doc["bufferViews"][a["bufferView"]]
                    start=20+size+8+view["byteOffset"]
                    self.assertTrue(all(0<=v[0]<=1 for v in struct.iter_unpack("<f",model[start:start+view["byteLength"]])))
                atlas=(target/"world_lightmap.png").read_bytes()
                self.assertEqual(struct.unpack_from(">2I",atlas,16),(2048,2048))
                from godot_lightmaps import stage_lightmaps
                self.assertEqual(stage_lightmaps(apk,target)["status"],"existing, preserved")
                self.assertEqual((target/"world_lightmap.png").read_bytes(),atlas)
                self.assertTrue((target/"world_lightmap.gdshader").is_file())
                from godot_audio_export import stage_audio,COUNTS
                import zipfile
                self.assertEqual(info["audio"]["counts"],COUNTS)
                self.assertEqual(info["audio"]["total"],11)
                with zipfile.ZipFile(apk) as z:
                    for category,count in COUNTS.items():
                        for i in range(count):
                            name=f"{category}{i}.wav"
                            self.assertEqual((target/"preview_audio"/name).read_bytes(),z.read("assets/preview_audio/"+name))
                self.assertEqual(stage_audio(apk,target),info["audio"])
                self.assertTrue((target/"game_audio.gd").is_file())
                from godot_map_events import stage_mission,stage_environment
                env_count=stage_environment(apk,target)
                env=json.loads((target/"environment_layout.json").read_text(encoding="utf-8"))
                self.assertEqual(env["map_sha256"],info["map_sha256"])
                self.assertGreaterEqual(env_count["entities"],16)
                self.assertEqual(stage_environment(apk,target),env_count)
                print("ENVIRONMENT INVENTORY:",json.dumps([e for e in env["environment"] if e["cls"] in ("env_fire","env_spark","asw_env_spark","info_particle_system","env_fog_controller")]),flush=True)
                from godot_map_events import stage_fog
                fog=stage_fog(apk,target)
                self.assertEqual(fog["controllers"],2)
                self.assertEqual(fog,stage_fog(apk,target))
                layout_fog=json.loads((target/"fog_layout.json").read_text(encoding="utf-8"))
                print("FOG INVENTORY:",json.dumps(layout_fog),flush=True)
                layout_count=stage_mission(apk,target)
                layout=json.loads((target/"mission_layout.json").read_text(encoding="utf-8"))
                self.assertEqual(layout["map_sha256"],info["map_sha256"])
                self.assertEqual({o["name"] for o in layout["objectives"]},{"poweron1","airlock1","escape2","Escape"})
                self.assertGreaterEqual(layout_count["panels"],5)
                self.assertEqual(stage_mission(apk,target),layout_count)
                groups={}
                for spawn in layout["spawners"]:
                    key=json.dumps(spawn["spawn_keys"],sort_keys=True)
                    groups.setdefault(key,[]).append(spawn["id"])
                print("FOREST WAVE KEYS:",json.dumps([[ids,json.loads(k)] for k,ids in groups.items()]),flush=True)
                print("FOREST MISSION LAYOUT:",json.dumps({k:layout[k] for k in ("panels","markers","objectives")}),flush=True)
                import os
                game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
                if game.is_dir():
                    from godot_color_correction import stage_color_correction
                    color=stage_color_correction(apk,target,game)
                    self.assertEqual(color,stage_color_correction(apk,target,game))
                    print("COLOR AND PARTICLE INVENTORY:",json.dumps(color),flush=True)
                    from godot_particles import stage_particles
                    particles=stage_particles(apk,target,game)
                    self.assertEqual(particles["placements"],11)
                    print("PARTICLE DEFINITIONS:",json.dumps(particles),flush=True)
                    from godot_particle_textures import stage_particle_textures
                    textures=stage_particle_textures(target,game)
                    self.assertEqual(textures,stage_particle_textures(target,game))
                    print("PARTICLE TEXTURES:",json.dumps(textures),flush=True)
                    from godot_world_materials import stage_world_materials
                    materials=stage_world_materials(apk,target,game)
                    self.assertEqual(materials,stage_world_materials(apk,target,game))
                    self.assertEqual(materials["surfaces"],58)
                    self.assertGreater(materials["base"],0)
                    print("WORLD MATERIAL EXPORT:",json.dumps(materials),flush=True)
                    from godot_ambient_audio import stage_ambient
                    ambient=stage_ambient(apk,target,game)
                    self.assertEqual(ambient,stage_ambient(apk,target,game))
                    self.assertEqual(ambient["emitters"]+len(ambient["unresolved"]),5)
                    print("AMBIENT AUDIO EXPORT:",json.dumps(ambient),flush=True)
                    from godot_skeletal_export import stage_skeletal,SPECS
                    actors=stage_skeletal(apk,target,game)
                    for actor in actors:
                        self.assertGreater(actor["textured_materials"],0)
                        self.assertLess(actor["bytes"],8*1024*1024)
                        self.assertEqual(set(actor["clips"]),set(SPECS[actor["name"]][2]))
                        raw=(target/(actor["name"]+"_skeletal.glb")).read_bytes()
                        length=struct.unpack_from("<I",raw,12)[0]
                        doc=json.loads(raw[20:20+length])
                        self.assertEqual(len(doc["skins"][0]["joints"]),actor["bones"])
                        self.assertEqual(doc["accessors"][doc["skins"][0]["inverseBindMatrices"]]["count"],actor["bones"])
                        for primitive in doc["meshes"][0]["primitives"]:
                            attrs=primitive["attributes"]
                            self.assertEqual(doc["accessors"][attrs["JOINTS_0"]]["count"],doc["accessors"][attrs["POSITION"]]["count"])
                            self.assertNotIn("targets",primitive)
                    self.assertTrue(all(a["status"]=="existing, preserved" for a in stage_skeletal(apk,target,game)))
                    print("SKELETAL EXPORT:",json.dumps(actors),flush=True)
                print("FOREST ENTRANCE GEOMETRY PARITY: OK",flush=True)
            self.assertTrue((target/"project.godot").is_file())
            self.assertTrue((target/"map.glb").is_file())
            print("LOCAL GODOT CONVERSION:",json.dumps(info),flush=True)
