import json,os,sys,tempfile,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from godot_missing_models import stage_missing_models
class ExtraModels(unittest.TestCase):
    def test_real(self):
        root=ROOT/".private-assets";apk=root/"AlienPort-personal.apk"
        game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
        if not apk.is_file() or not game.is_dir():self.skipTest("private resources absent")
        with tempfile.TemporaryDirectory() as tmp:
            p=Path(tmp)
            (p/"map_info.json").write_bytes((root/"godot-preview/map_info.json").read_bytes())
            result=stage_missing_models(apk,p,game)
            print("EXTRA MODEL EXPORT:",json.dumps(result),flush=True)
            self.assertEqual(result,stage_missing_models(apk,p,game))
            self.assertEqual(len(result["entities"]),9)
            self.assertFalse(result["missing"])
            self.assertTrue(all(not r["untextured"] for r in result["entities"]))

            from godot_missing_models import stage_pickups
            pickups=stage_pickups(apk,p,game)
            print("ORIGINAL PICKUP EXPORT:",json.dumps(pickups),flush=True)
            self.assertEqual(pickups,stage_pickups(apk,p,game))
            self.assertEqual([r["id"] for r in pickups["entities"]],[37,200,206,207,475,476])
            self.assertFalse(pickups["missing"])
            self.assertTrue(all(not r["untextured"] for r in pickups["entities"]))

            from godot_computer_layout import stage_computers
            computers=stage_computers(apk,p,game)
            print("COMPUTER LAYOUT:",json.dumps({"computers":[{"id":c["id"],"mail":c.get("mail",{}).get("path"),"messages":len(c.get("mail",{}).get("messages",[])),"attempts":c.get("mail",{}).get("attempts",[]),"keys":c["keys"]} for c in computers["computers"]],"turrets":computers["turrets"]}),flush=True)
            self.assertEqual(computers,stage_computers(apk,p,game))
            self.assertEqual([c["id"] for c in computers["computers"]],[106,496,879])
            self.assertTrue(all(c["mail"].get("messages") or c["mail"].get("missing") for c in computers["computers"] if c["keys"].get("mailfile")))
            self.assertEqual(len(computers["turrets"]),1)
            self.assertEqual(computers["turrets"][0]["name"],"turret1")

    def test_mail_parser(self):
        from godot_computer_layout import mail_content
        raw='"CustomRoot" { "MailAccountName" "A" "mailsubject1" "Test" "MailBody1A" "First" "MailBody1B" "Second" }'.encode("utf-16")
        data=mail_content("fixture",lambda p:raw if p.endswith("_english.txt") else None)
        self.assertEqual(data["language"],"english")
        self.assertEqual(data["messages"][0]["body"],"First\n\nSecond")
        self.assertTrue(mail_content("missing",lambda p:None)["missing"])
