import importlib.util
import os
from pathlib import Path
import struct
import unittest
import tempfile
import json

ROOT=Path(__file__).resolve().parents[1]
SPEC=importlib.util.spec_from_file_location("runtime_inventory",ROOT/"tools/runtime_inventory.py")
runtime=importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(runtime)

def pe_fixture():
    data=bytearray(1024)
    data[:2]=b"MZ"
    struct.pack_into("<I",data,60,64)
    data[64:68]=b"PE\0\0"
    struct.pack_into("<HHIIIHH",data,68,0x14c,1,0,0,0,224,0)
    opt=88
    struct.pack_into("<H",data,opt,0x10b)
    struct.pack_into("<I",data,opt+28,0x400000)
    struct.pack_into("<I",data,opt+60,512)
    struct.pack_into("<I",data,opt+92,16)
    struct.pack_into("<II",data,opt+104,0x1000,40)
    struct.pack_into("<4I",data,opt+224+8,512,0x1000,512,512)
    struct.pack_into("<5I",data,512,0,0,0,0x1040,0)
    data[576:587]=b"engine.dll\0"
    return bytes(data)

class RuntimeInventoryTest(unittest.TestCase):
    def test_pe_imports(self):
        report=runtime.inspect_pe(pe_fixture())
        self.assertEqual(report["machine"],"x86")
        self.assertEqual(report["imports"],["engine.dll"])
        with self.assertRaises(ValueError):runtime.inspect_pe(pe_fixture()[:600])
    def test_partial_delay_import_table(self):
        data=bytearray(pe_fixture())
        struct.pack_into("<II",data,88+96+13*8,0x1080,64)
        struct.pack_into("<8I",data,640,1,0x10e0,0,0,0,0,0,0)
        with self.assertRaises(ValueError):
            runtime.inspect_pe(data)
        report=runtime.inspect_pe(data,allow_partial=True)
        self.assertEqual(report["machine"],"x86")
        self.assertEqual(report["imports"],["engine.dll"])
        self.assertEqual(report["delay_imports"],[])
        self.assertIn("directory 13",report["import_errors"]["delay_imports"])
        graph=runtime.dependency_report({"game.exe":report})
        self.assertIn("game.exe",graph["incomplete_import_tables"])
        self.assertEqual(graph["invalid_binaries"],[])

    def test_bad_import_name_reports_location(self):
        data=bytearray(pe_fixture())
        struct.pack_into("<I",data,524,0x1050)
        with self.assertRaisesRegex(ValueError,"directory 1, descriptor 0"):
            runtime.inspect_pe(data)

    def test_indirect_dependencies(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)
            (root/"bin").mkdir()
            def binary(name, dependency):
                data=bytearray(pe_fixture())
                data[576:640]=bytes(64)
                data[576:576+len(dependency)]=dependency.encode("ascii")
                (root/"bin"/name).write_bytes(data)
            binary("engine.dll","helper.dll")
            binary("helper.dll","external.dll")
            (root/"bin"/"broken.dll").write_bytes(b"bad")
            report=runtime.inventory(root)["dependency_report"]
            self.assertEqual(report["scanned_binaries"],3)
            self.assertEqual(report["local_candidate_edges"],1)
            self.assertEqual(report["external_by_importer"],{"external.dll":["bin/helper.dll"]})
            self.assertEqual(report["invalid_binaries"],["bin/broken.dll"])
            self.assertFalse(report["loader_resolution_verified"])

    def test_dependency_candidates(self):
        def record(machine, bits, names):
            return {"machine":machine,"bits":bits,"imports":names}
        records={"game.exe":record("x86",32,["helper.dll","wrong.dll"]),
                 "bin/helper.dll":record("x86",32,[]),
                 "other/helper.dll":record("arm64",64,[]),
                 "bin/wrong.dll":record("arm64",64,[])}
        report=runtime.dependency_report(records)
        self.assertEqual(report["local_candidate_edges"],1)
        self.assertEqual(report["no_same_arch_candidate"],{"wrong.dll":["game.exe"]})
        self.assertEqual(report["ambiguous_local_names"]["helper.dll"],["bin/helper.dll","other/helper.dll"])

    @unittest.skipUnless(os.name=="nt","Windows local installation only")
    def test_local_runtime_optional(self):
        root=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
        if not (root/"reactivedrop/maps").is_dir():self.skipTest("Original game not installed")
        report=runtime.inventory(root)
        self.assertFalse(report["android_abi_proven"])
        print("LOCAL RUNTIME INVENTORY:",json.dumps(report,ensure_ascii=True),flush=True)
