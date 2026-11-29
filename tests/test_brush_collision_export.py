import json,sys,tempfile,unittest,zipfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from godot_brush_collision import vertices,stage_collision
from godot_export import read_entry
class BrushCollisionExport(unittest.TestCase):
    def test_cube(self):
        p=[(1,0,0,10),(-1,0,0,0),(0,1,0,10),(0,-1,0,0),(0,0,1,10),(0,0,-1,0)]
        self.assertEqual(set(vertices(p)),{(x,y,z) for x in (0,10) for y in (0,10) for z in (0,10)})
        with self.assertRaises(ValueError):vertices(p[:-1]+[(0,0,-1,-10)])
    def test_real(self):
        root=ROOT/".private-assets";apk=root/"AlienPort-personal.apk"
        if not apk.exists():self.skipTest("private APK absent")
        with tempfile.TemporaryDirectory() as tmp:
            p=Path(tmp)
            (p/"map_info.json").write_bytes((root/"godot-preview/map_info.json").read_bytes())
            result=stage_collision(apk,p)
            self.assertEqual(result,stage_collision(apk,p))
            self.assertGreater(result["world"],0)
            print("BRUSH COLLISION EXPORT:",json.dumps(result),flush=True)
            # One real submodel brush is degenerate; preserve explicit unresolved record.
            self.assertEqual(result["errors"],[{"entity":189,"brush":373,"reason":"degenerate convex brush"}])

    def test_real_visuals(self):
        root=ROOT/".private-assets";apk=root/"AlienPort-personal.apk"
        if not apk.exists():self.skipTest("private APK absent")
        import os
        from godot_brush_visuals import stage_brush_visuals
        game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
        if not game.is_dir():self.skipTest("local game absent")
        with tempfile.TemporaryDirectory() as tmp:
            p=Path(tmp)
            (p/"map_info.json").write_bytes((root/"godot-preview/map_info.json").read_bytes())
            report=stage_brush_visuals(apk,p,game)
            print("BRUSH VISUAL EXPORT:",json.dumps(report),flush=True)
            self.assertEqual(report,stage_brush_visuals(apk,p,game))
            self.assertEqual([e["id"] for e in report["entities"]],[408])
            self.assertTrue(all(r["resolved"] for r in report["materials"]))
