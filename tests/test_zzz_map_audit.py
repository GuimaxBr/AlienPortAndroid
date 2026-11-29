import json,os,sys,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from godot_map_audit import audit
class LiveMapAudit(unittest.TestCase):
    def test_private_live_map_audit(self):
        private=ROOT/".private-assets"
        apk=private/"AlienPort-personal.apk";root=private/"godot-preview"
        if not apk.is_file() or not (root/"map.glb").is_file():self.skipTest("private project absent")
        game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
        report=audit(apk,root,game)
        print("LIVE MAP AUDIT:",json.dumps(report,separators=(",",":")),flush=True)
        self.assertEqual(report["world"]["map_triangles"],report["world"]["lit_triangles"])
        self.assertFalse(report["entities"]["missing_ids"])
        self.assertEqual(report["world"]["source_triangles"]-report["world"]["stream_check"]["degenerate"],report["world"]["map_triangles"])
        for check in report["world"]["stream_check"]["checks"].values():
            self.assertFalse(check["stream_mismatches"])
            self.assertFalse(check["missing"])
