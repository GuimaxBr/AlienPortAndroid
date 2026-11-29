"""Regression checks for original static and detail lighting, without exporting assets."""
import json, struct, sys, unittest
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from godot_static_lighting import vhv

class StaticLightingTests(unittest.TestCase):
    def fixture(self):
        raw = bytearray(1024)
        struct.pack_into("<6I", raw, 0, 2, 12345, 0, 4, 3, 2)
        struct.pack_into("<III", raw, 40, 0, 2, 512)
        struct.pack_into("<III", raw, 68, 1, 1, 520)
        raw[512:524] = bytes(range(12))
        return raw

    def test_vhv_order_and_payload(self):
        self.assertEqual(vhv(self.fixture(), 12345),
                         [(0, 2, bytes(range(8))), (1, 1, bytes(range(8, 12)))])

    def test_vhv_rejects_malformed_layout(self):
        with self.assertRaises(ValueError):
            vhv(self.fixture(), 42)
        for offset, value in [(0, 1), (12, 3), (16, 4), (40, 8), (48, 513), (76, 1024)]:
            with self.subTest(offset=offset):
                raw = self.fixture()
                struct.pack_into("<I", raw, offset, value)
                with self.assertRaises(ValueError):
                    vhv(raw, 12345)

    def test_live_static_atlas_layout(self):
        root = ROOT / ".private-assets" / "godot-preview"
        manifest = root / "static_lighting.json"
        if not manifest.is_file():
            self.skipTest("private lighting not staged")
        data = json.loads(manifest.read_text())
        original = json.loads((root / "map_info.json").read_text())
        self.assertEqual(data["map_sha256"], original["map_sha256"])
        self.assertEqual(data["matched"], data["total"])
        self.assertFalse(data["missing"])
        self.assertEqual(len({r["index"] for r in data["records"]}), data["total"])
        self.assertEqual(len({r["node"] for r in data["records"]}), data["total"])
        end = 0
        for record in sorted(data["records"], key=lambda r: r["row"]):
            self.assertEqual(record["row"], end)
            self.assertEqual(record["rows"], (record["vertices"] + data["width"] - 1) // data["width"])
            end += record["rows"]
        self.assertEqual(end, data["height"])
        self.assertEqual(sum(r["vertices"] for r in data["records"]), data["vertices"])
        with (root / "static_light_atlas.png").open("rb") as png:
            self.assertEqual(png.read(8), b"\x89PNG\r\n\x1a\n")
            self.assertEqual(struct.unpack(">I4sII", png.read(16)), (13, b"IHDR", data["width"], data["height"]))

    def test_live_detail_styles(self):
        root = ROOT / ".private-assets" / "godot-preview"
        manifest = root / "detail_lighting.json"
        if not manifest.is_file():
            self.skipTest("private detail lighting not staged")
        data = json.loads(manifest.read_text())
        original = json.loads((root / "map_details.json").read_text())
        self.assertEqual(data["map_sha256"], original["map_sha256"])
        self.assertEqual(data["records"], original["source_count"])
        self.assertEqual(data["states"], [9, 8, 12, 14, 30])
        self.assertEqual(data["style_entries"], sum(data["style_counts"].values()))
        self.assertGreater(data["changed"], 0)
        self.assertEqual(data["height"], len(data["states"]))
