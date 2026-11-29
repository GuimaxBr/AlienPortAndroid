"""Source VTF face/mip decoding and private reflection manifest regressions."""
import hashlib,json,os,shutil,struct,sys,tempfile,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"tools"))
from godot_reflections import cube_faces,cube_atlas,stage_reflections

class ReflectionTests(unittest.TestCase):
    def fixture(self,minor,fmt,first,mips=2):
        header=bytearray(88 if minor>=3 else 64)
        header[:4]=b"VTF\0"
        struct.pack_into("<IIIHHIHH",header,4,7,minor,len(header),2,2,0x4000,1,first)
        struct.pack_into("<iBi",header,52,fmt,mips,-1)
        if minor>=2:struct.pack_into("<H",header,63,1)
        if minor>=3:
            struct.pack_into("<I",header,68,1)
            header[80:84]=b"\x30\0\0\0"
            struct.pack_into("<I",header,84,len(header))
        nfaces=7 if minor<5 and first!=65535 else 6
        data=bytearray()
        for level in range(mips-1,-1,-1):
            side=max(1,2>>level)
            for i in range(nfaces):
                if fmt==24:
                    pixel=struct.pack("<4e",i/8,level/4,.25,1)
                else:
                    pixel=bytes((i*30,level*20,100,255))
                data.extend(pixel*side*side)
        return bytes(header+data)

    def test_hdr_faces_and_mips(self):
        raw=self.fixture(5,24,0)
        side,faces,meta=cube_faces(raw)
        self.assertEqual((side,meta["stored_faces"],meta["format"]),(2,6,24))
        self.assertEqual(len(faces),6)
        self.assertEqual(faces[0][:4],bytes((0,0,136,255)))
        self.assertGreater(faces[5][0],faces[1][0])
        side,faces,_=cube_faces(raw,limit=1)
        self.assertEqual(side,1)
        self.assertEqual(faces[0][1],136)

    def test_legacy_spheremap_and_gutters(self):
        raw=self.fixture(0,0,0)
        side,faces,meta=cube_faces(raw)
        self.assertEqual((side,meta["stored_faces"]),(2,7))
        self.assertEqual([f[0] for f in faces],[0,30,60,90,120,150])
        self.assertEqual(struct.unpack_from(">II",cube_atlas(side,faces),16),(12,8))
        with self.assertRaises(ValueError):cube_faces(raw[:-3])
        with self.assertRaises(ValueError):cube_atlas(side,faces[:-1])

    def test_live_original_probes(self):
        root=ROOT/".private-assets"/"godot-preview"
        apk=root.parent/"AlienPort-personal.apk"
        if not (root/"reflection_lighting.json").exists() or not apk.exists():
            self.skipTest("private reflection stage absent")
        old=json.loads((root/"reflection_lighting.json").read_text())
        self.assertFalse(old["missing"])
        self.assertEqual((len(old["probes"]),len(old["world"]),len(old["props"])),(5,31,6))
        for row in old["cubes"].values():
            blob=(root/"reflection_materials"/row["file"]).read_bytes()
            self.assertEqual(hashlib.sha256(blob).hexdigest(),row["sha256"])
        game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
        with tempfile.TemporaryDirectory() as temp:
            dst=Path(temp)
            for file in ("map_info.json","world_materials.json","prop_materials.json"):
                shutil.copy2(root/file,dst/file)
            report=stage_reflections(apk,dst,game)
            self.assertFalse(report["missing"])
            self.assertEqual(json.loads((dst/"reflection_lighting.json").read_text()),old)
            audit=json.loads((dst/"reflection_audit.json").read_text())
            print("ORIGINAL CUBEMAP AUDIT:",json.dumps(audit,separators=(",",":")),flush=True)
