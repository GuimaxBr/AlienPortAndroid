import os
from pathlib import Path
import sys
import tempfile
import unittest
import json
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
from compat_preflight import inspect_install, core_layout, CORE_MODULES

class CompatibilityPreflightTest(unittest.TestCase):
    def test_read_only_inventory(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)
            (root/"reactivedrop/maps").mkdir(parents=True)
            (root/"reactivedrop/maps/lobby.bsp").write_bytes(b"map")
            (root/"reactivedrop/gameinfo.txt").write_bytes(b"abc")
            r=inspect_install(root)
            self.assertEqual((r["files"],r["bytes"]),(2,6))
            self.assertTrue(r["map_present"] and r["gameinfo_present"])
            self.assertFalse(r["runtime_compatibility_verified"])
            self.assertIn("engine.dll",r["missing_core_modules"])

    def test_exact_core_layout(self):
        valid = {"machine": "x86", "bits": 32}
        modules = {path: dict(valid) for path in CORE_MODULES}
        self.assertTrue(core_layout(modules)["expected_layout_complete"])
        modules["swarm/bin/client.dll"] = modules.pop("reactivedrop/bin/client.dll")
        modules["bin/engine.dll"] = {"error": "PE signature"}
        modules["bin/tier0.dll"] = {"machine": "arm64", "bits": 64}
        report = core_layout(modules)
        self.assertEqual(report["missing"], ["reactivedrop/bin/client.dll"])
        self.assertEqual(report["invalid_pe"], ["bin/engine.dll"])
        self.assertEqual(report["unexpected_architecture"], ["bin/tier0.dll"])
        self.assertFalse(report["expected_layout_complete"])

    @unittest.skipUnless(os.name=="nt","local installation only")
    def test_local_install(self):
        game=Path(os.environ.get("PROGRAMFILES(X86)",r"C:\Program Files (x86)"))/"Steam/steamapps/common/Alien Swarm Reactive Drop"
        if not game.is_dir():self.skipTest("game not installed")
        r=inspect_install(game)
        print("LOCAL COMPAT PREFLIGHT:",json.dumps(r),flush=True)
        self.assertFalse(r["runtime_compatibility_verified"])
        self.assertGreater(r["files"],0)
