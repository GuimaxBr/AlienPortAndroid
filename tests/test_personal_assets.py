import hashlib
import importlib.util
from pathlib import Path
import struct
import tempfile
import unittest

SPEC = importlib.util.spec_from_file_location("personal", Path(__file__).resolve().parents[1] / "tools/build_personal_apk.py")
personal = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(personal)

class PersonalAssetsTest(unittest.TestCase):
    def test_pick_and_stage(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            maps = root / "reactivedrop/maps"
            maps.mkdir(parents=True)
            b = bytearray(1064)
            struct.pack_into("<4si", b, 0, b"VBSP", 20)
            struct.pack_into("<4i", b, 8+3*16, 1036, 24, 0, 0)
            struct.pack_into("<4i", b, 8+12*16, 1060, 4, 0, 0)
            struct.pack_into("<HH", b, 1060, 0, 1)
            valid = maps / "sample.bsp"
            valid.write_bytes(b)
            (maps / "broken.bsp").write_bytes(b"VBSP")
            self.assertEqual(personal.pick_map(root), valid)
            target = root / "stage"
            self.assertEqual(personal.stage_map(valid, target), hashlib.sha256(b).hexdigest())
            self.assertEqual((target / "original_map.bsp").read_bytes(), b)
            self.assertIn("sample.bsp", (target / "original_map.txt").read_text())
            with self.assertRaises(SystemExit):
                personal.pick_map(root, "../sample.bsp")
            struct.pack_into("<HH", b, 1060, 0, 2)
            valid.write_bytes(b)
            with self.assertRaises(ValueError):
                personal.validate_map(valid)
