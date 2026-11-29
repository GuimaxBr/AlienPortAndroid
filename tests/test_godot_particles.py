import sys
import struct
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
from godot_particles import parse_pcf,definitions

class ParticleTest(unittest.TestCase):
    def test_binary_v2(self):
        strings=[b"DmeParticleSystemDefinition",b"emitters",b"DmeParticleOperator",b"emission_rate"]
        raw=b"<!-- dmx encoding binary 2 format pcf 1 -->\n\0"+struct.pack("<H",len(strings))+b"\0".join(strings)+b"\0"
        raw+=struct.pack("<i",2)
        raw+=struct.pack("<h",0)+b"water\0"+bytes(16)
        raw+=struct.pack("<h",2)+b"emit_continuously\0"+bytes(16)
        raw+=struct.pack("<ihBii",1,1,15,1,1)
        raw+=struct.pack("<ihBf",1,3,3,15.5)
        parsed=parse_pcf(raw)
        self.assertEqual(definitions(parsed,{"water"})["water"]["attrs"]["emitters"][0]["attrs"]["emission_rate"],15.5)
        with self.assertRaises(ValueError):parse_pcf(raw[:-1])

    def test_sheet_resource(self):
        from godot_particle_textures import sheet
        body=struct.pack("<II",0,1)+struct.pack("<IIIf",0,1,2,2.0)
        body+=struct.pack("<5f",1,0,0,.5,1)+struct.pack("<5f",1,.5,0,1,1)
        raw=bytearray(88)
        raw[:4]=b"VTF\0"
        struct.pack_into("<3i",raw,4,7,3,88)
        struct.pack_into("<i",raw,68,1)
        raw[80:83]=b"\x10\0\0"
        struct.pack_into("<I",raw,84,88)
        raw+=struct.pack("<I",len(body))+body
        self.assertEqual(sheet(raw),[(1.,0.,0.,.5,1.),(1.,.5,0.,1.,1.)])
        with self.assertRaises(ValueError):sheet(raw[:-1])
