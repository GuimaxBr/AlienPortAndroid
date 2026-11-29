"""Regression tests for Source directional luxels and private normal maps."""
import hashlib,json,struct,sys,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from godot_directional_lighting import DirectionalAtlas

class DirectionalLightingTest(unittest.TestCase):
    def test_three_planes_padding_and_style_mask(self):
        atlas=DirectionalAtlas.__new__(DirectionalAtlas)
        # One luxel, flat plus three distinct directional RGBExp32 planes,
        # followed by a second style whose first directional plane adds red.
        sample=lambda r,g,b: bytes((r,g,b,0))
        raw=b"".join([sample(0,0,0),sample(64,0,0),sample(0,128,0),sample(0,0,255),
                      sample(0,0,0),sample(64,0,0),sample(0,0,0),sample(0,0,0)])
        atlas.bump=[(1,1,1,1,[0,32],raw,0,4)]
        self.assertEqual(atlas.dimensions(),(3,3))
        def pixel(image,x,y):
            p=4*(y*6+x)
            return tuple(image[p:p+4])
        off,on=atlas.compose(0),atlas.compose(1)
        self.assertEqual(pixel(off,1,1),(136,0,0,255))
        self.assertEqual(pixel(on,1,1),(186,0,0,255))
        self.assertEqual(pixel(off,4,1),(0,186,0,255))
        self.assertEqual(pixel(off,1,4),(0,0,255,255))
        self.assertEqual(pixel(off,0,0),pixel(off,1,1))
        self.assertEqual(pixel(off,4,4),(0,0,0,0))

    def test_private_manifest(self):
        root=ROOT/".private-assets"/"godot-preview"
        path=root/"directional_lighting.json"
        if not path.exists():self.skipTest("private stage absent")
        data=json.loads(path.read_text())
        self.assertEqual(data["map_sha256"],json.loads((root/"map_info.json").read_text())["map_sha256"])
        self.assertFalse(data["missing"])
        self.assertEqual((data["faces"],data["switched_faces"]),(504,158))
        self.assertEqual((len(data["world"]),len(data["props"])),(37,42))
        self.assertEqual([r["mask"] for r in data["states"]],[9,8,12,14,30])
        self.assertEqual(len({r["sha256"] for r in data["states"]}),5)
        folder=root/"directional_materials"
        for r in data["states"]:
            png=(folder/r["file"]).read_bytes()
            self.assertEqual(hashlib.sha256(png).hexdigest(),r["sha256"])
            self.assertEqual(struct.unpack_from(">II",png,16),(2*data["width"],2*data["height"]))
        files=set()
        for r in data["world"]+data["props"]:
            self.assertIn("normal",r)
            for k in ("normal","normal2"):
                if k not in r:continue
                tex=r[k];files.add(tex["file"])
                png=(folder/tex["file"]).read_bytes()
                self.assertEqual(hashlib.sha256(png).hexdigest(),tex["sha256"])
                self.assertEqual(struct.unpack_from(">II",png,16),tuple(tex["size"]))
        self.assertEqual(len(files),data["textures"])
