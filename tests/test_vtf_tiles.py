import importlib.util
from pathlib import Path
import struct
import unittest

SPEC=importlib.util.spec_from_file_location("tiles",Path(__file__).resolve().parents[1]/"tools/vtf_tiles.py")
tiles=importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(tiles)

class VtfTilesTest(unittest.TestCase):
    def fixture(self,format,pixels):
        data=bytearray(80)
        data[:4]=b"VTF\0"
        struct.pack_into("<3i",data,4,7,2,80)
        struct.pack_into("<2H",data,16,4,4)
        struct.pack_into("<H",data,24,1)
        struct.pack_into("<i",data,52,format)
        data[56]=1
        struct.pack_into("<H",data,63,1)
        return data+pixels
    def test_rgb_dxt_and_limits(self):
        red=self.fixture(13,struct.pack("<HHI",0xf800,0x07e0,0))
        self.assertEqual(tiles.decode_tile(red,4),bytes((255,0,0,255))*16)
        rgb=self.fixture(2,bytes((1,2,3))*16)
        self.assertEqual(tiles.decode_tile(rgb,4),bytes((1,2,3,255))*16)
        with self.assertRaises(ValueError):
            tiles.decode_tile(red[:-1])
        with self.assertRaises(ValueError):
            tiles.decode_tile(red,129)

    def test_alpha_formats(self):
        rgba=self.fixture(0,bytes((20,30,40,64))*16)
        self.assertEqual(tiles.decode_tile(rgba,4,True),bytes((20,30,40,64))*16)
        dxt1=self.fixture(20,struct.pack("<HHI",0,0xffff,0xffffffff))
        self.assertEqual(tiles.decode_tile(dxt1,4,True),bytes(64))
        dxt3=self.fixture(14,bytes([0x77])*8+struct.pack("<HHI",0xf800,0,0))
        self.assertEqual(tiles.decode_tile(dxt3,4,True),bytes((255,0,0,119))*16)
        dxt5=self.fixture(15,bytes([180,40])+bytes(6)+struct.pack("<HHI",0xf800,0,0))
        self.assertEqual(tiles.decode_tile(dxt5,4,True),bytes((255,0,0,180))*16)
        self.assertEqual(len(tiles.decode_tile(rgba,256,True)),256*256*4)

    def test_multiframe(self):
        raw=bytearray(self.fixture(0,bytes((255,0,0,255))*16+bytes((0,255,0,128))*16))
        struct.pack_into("<H",raw,24,2)
        with self.assertRaises(ValueError):tiles.decode_tile(raw,4,True)
        self.assertEqual(tiles.decode_tile(raw,4,True,frame=0),bytes((255,0,0,255))*16)
        self.assertEqual(tiles.decode_tile(raw,4,True,frame=1),bytes((0,255,0,128))*16)
