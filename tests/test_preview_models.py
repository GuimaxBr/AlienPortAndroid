import importlib.util
from pathlib import Path
import struct
import tempfile
import unittest
import math

SPEC=importlib.util.spec_from_file_location("models",Path(__file__).resolve().parents[1]/"tools/collect_preview_models.py")
models=importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(models)

def fixture():
    mdl=bytearray(540)
    mdl[:4]=b"IDST"
    struct.pack_into("<2i",mdl,4,48,123)
    struct.pack_into("<2i",mdl,232,1,240)
    struct.pack_into("<4i",mdl,240,0,1,1,16)
    struct.pack_into("<5i",mdl,256+72,1,148,3,0,0)
    struct.pack_into("<4i",mdl,404,0,0,3,0)
    vvd=bytearray(64+3*48)
    vvd[:4]=b"IDSV"
    struct.pack_into("<4i",vvd,4,4,123,1,3)
    struct.pack_into("<4i",vvd,48,0,64,64,208)
    for i,xyz in enumerate(((0,0,0),(10,0,0),(0,10,0))):
        struct.pack_into("<3f",vvd,64+i*48+16,*xyz)
    vtx=bytearray(158)
    struct.pack_into("<i",vtx,0,7)
    struct.pack_into("<i",vtx,16,123)
    struct.pack_into("<2i",vtx,28,1,36)
    struct.pack_into("<2i",vtx,36,1,8)
    struct.pack_into("<2i",vtx,44,1,8)
    struct.pack_into("<2if",vtx,52,1,12,0)
    struct.pack_into("<2iB",vtx,64,1,9,0)
    struct.pack_into("<6iB",vtx,73,3,25,3,52,1,58,0)
    for j in range(3):
        struct.pack_into("<H",vtx,98+j*9+4,j)
    struct.pack_into("<3H",vtx,125,0,1,2)
    struct.pack_into("<4iHB2i",vtx,131,3,0,3,0,0,1,0,0)
    return bytes(mdl),bytes(vvd),bytes(vtx)

def bsp_fixture():
    data=bytearray(1036)
    struct.pack_into("<4si",data,0,b"VBSP",20)
    props=struct.pack("<i128sii",1,b"models/test.mdl",0,1)+struct.pack("<6fH",100,200,300,0,90,0,0)+bytes(30)
    off=len(data);size=20+len(props)
    struct.pack_into("<4i",data,8+35*16,off,size,0,0)
    data.extend(struct.pack("<iIHHii",1,0x73707270,0,4,off+20,len(props)))
    data.extend(props)
    return bytes(data)

class PreviewModelsTest(unittest.TestCase):
    def test_geometry_and_stage(self):
        mdl,vvd,vtx=fixture()
        mesh=models.mdl_triangles(mdl,vvd,vtx)
        self.assertEqual(mesh,[(0,0,0),(10,0,0),(0,10,0)])
        self.assertEqual(models.mdl_triangles(mdl,vvd,vtx,lod_level=2),mesh)
        textured=models.mdl_triangles(mdl,vvd,vtx,textured=True)
        self.assertEqual(textured[0],((0,0,0),(0,0),()))
        with self.assertRaises(ValueError):
            models.mdl_triangles(mdl,vvd,vtx[:50])
        data=bsp_fixture()
        props,version=models.static_props(data)
        self.assertEqual((version,len(props)),(4,1))
        files={"models/test.mdl":mdl,"models/test.vvd":vvd,"models/test.dx90.vtx":vtx}
        with tempfile.TemporaryDirectory() as folder:
            p=Path(folder)
            report=models.stage_models(data,p,files.get)
            self.assertEqual((report["rendered"],report["triangles"]),(1,1))
            raw=(p/"preview_props.bin").read_bytes()
            self.assertEqual(struct.unpack_from("<4sII",raw),(b"APM1",1,1))
            vertex=struct.unpack_from("<3f",raw,44+12)
            self.assertAlmostEqual(vertex[0],100)
            self.assertAlmostEqual(vertex[1],210)
            self.assertAlmostEqual(vertex[2],300)
            report=models.stage_models(data,p,files.get,lambda candidates: "models/test")
            raw=(p/"preview_props.bin").read_bytes()
            self.assertEqual(struct.unpack_from("<4sII",raw),(b"APM2",1,1))
            self.assertEqual(struct.unpack_from("<I",raw,44)[0],1)
            self.assertEqual(report["material_types"],1)
            report=models.stage_instances(data,p,files.get,lambda candidates: "models/test")
            raw=(p/"preview_props.bin").read_bytes()
            self.assertEqual(struct.unpack_from("<4sII",raw),(b"APM4",1,1))
            self.assertEqual(report["instances"],1)
            self.assertEqual(report["unique_triangles"],1)
            self.assertEqual(struct.unpack_from("<i",raw,len(raw)-4)[0],-1)

    def test_entity_props(self):
        data=bytearray(bsp_fixture())
        entity=b'{ "classname" "prop_dynamic" "model" "models/test.mdl" "origin" "1 2 3" "angles" "0 45 0" "skin" "2" "body" "1" }\n{ "classname" "prop_dynamic" "model" "models/test.mdl" "origin" "1 2 3" "parentname" "door" }\0'
        struct.pack_into("<4i",data,8,len(data),len(entity),0,0)
        data.extend(entity)
        self.assertEqual(models.entity_props(data),[("models/test.mdl",(1,2,3,0,45,0),2,1)])
        mdl,vvd,vtx=fixture()
        files={"models/test.mdl":mdl,"models/test.vvd":vvd,"models/test.dx90.vtx":vtx}
        with tempfile.TemporaryDirectory() as folder:
            report=models.stage_instances(data,Path(folder),files.get,lambda _: None)
            self.assertEqual(report["entity_props"],1)
            self.assertEqual(report["instances"],2)
            self.assertEqual(report["decoded_models"],2)

    def test_asw_door_rest_model(self):
        data=bytearray(bsp_fixture())
        entity=b'{ "classname" "worldspawn" } { "classname" "asw_door" "model" "models/test.mdl" "origin" "10 20 30" "angles" "0 90 0" }'
        struct.pack_into("<4i",data,8,len(data),len(entity),0,0)
        data.extend(entity)
        self.assertEqual(models.entity_props(data),[("models/test.mdl",(10,20,30,0,90,0),0,0)])
        self.assertEqual(models.entity_props(data,with_ids=True)[0][-1],1)
        mdl,vvd,vtx=fixture()
        files={"models/test.mdl":mdl,"models/test.vvd":vvd,"models/test.dx90.vtx":vtx}
        with tempfile.TemporaryDirectory() as folder:
            report=models.stage_instances(data,Path(folder),files.get,lambda _:None)
            self.assertEqual(report["entity_props"],1)
            self.assertEqual(report["instances"],2)
            self.assertEqual(report["linked_entities"],1)
            raw=(Path(folder)/"preview_props.bin").read_bytes()
            self.assertEqual([struct.unpack_from("<i",raw,len(raw)-36)[0],struct.unpack_from("<i",raw,len(raw)-4)[0]],[-1,1])
