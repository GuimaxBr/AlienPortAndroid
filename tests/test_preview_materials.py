import hashlib
import importlib.util
import io
from pathlib import Path
import struct
import tempfile
import unittest
import zipfile

SPEC = importlib.util.spec_from_file_location("preview", Path(__file__).resolve().parents[1] / "tools/collect_preview_materials.py")
preview = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(preview)

class PreviewMaterialTests(unittest.TestCase):
    def test_local_vpk_and_patch(self):
        with tempfile.TemporaryDirectory() as tmp:
            game=Path(tmp)
            root=game/"reactivedrop"
            root.mkdir()
            texture=b"VTF\0"+"fixture".encode()
            tree=(b"vtf\0materials/base\0sample\0"+
                  struct.pack("<IHHIIH",0,0,0,0,len(texture),65535)+b"\0\0\0")
            (root/"pak01_dir.vpk").write_bytes(struct.pack("<III",0x55AA1234,1,len(tree))+tree)
            (root/"pak01_000.vpk").write_bytes(texture)
            (root/"materials/base").mkdir(parents=True)
            (root/"materials/base/sample.vmt").write_text('LightmappedGeneric { "$basetexture" "base/sample" }')
            pak=io.BytesIO()
            with zipfile.ZipFile(pak,"w") as z:
                z.writestr("materials/maps/sample.vmt",'patch { "include" "materials/base/sample.vmt" }')
            data=bytearray(1036)
            struct.pack_into("<4si",data,0,b"VBSP",20)
            for number,chunk in ((43,b"maps/sample\0"),(44,struct.pack("<i",0)),(40,pak.getvalue())):
                struct.pack_into("<4i",data,8+number*16,len(data),len(chunk),0,0)
                data.extend(chunk)
            bsp=root/"test.bsp"
            bsp.write_bytes(data)
            stage=game/"stage"
            stage.mkdir()
            report=preview.stage_materials(game,bsp,stage)
            self.assertEqual(report["resolved"],1)
            name=hashlib.sha256(b"maps/sample").hexdigest()+".vtf"
            self.assertEqual((stage/"preview_materials"/name).read_bytes(),texture)
            self.assertIsNone(preview.normal("../secret"))
