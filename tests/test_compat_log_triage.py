import sys
from pathlib import Path
import unittest

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
from compat_log_triage import classify, MAX_BYTES

class CompatLogTriageTest(unittest.TestCase):
    def test_multiple_signals_without_raw_log(self):
        r=classify("err:module:import_dll Library sample.dll not found\n"
                   "SteamAPI_Init failed\n"
                   "err:vulkan: failed to create Vulkan device\n"
                   "Unhandled page fault at address 1234\n"
                   "private credential example")
        self.assertEqual(set(r["categories"]),{"missing_module","steam","graphics","exception"})
        self.assertEqual(r["categories"]["graphics"]["first_lines"],[3])
        self.assertFalse(r["runtime_verified"])
        self.assertNotIn("private credential",str(r))
    def test_unknown_is_not_success(self):
        r=classify("fixme: harmless message\nDesktop started")
        self.assertEqual(r["status"],"no_recognized_signals")
        self.assertFalse(r["runtime_verified"])
    def test_resource_and_architecture_signals(self):
        r=classify("Bad EXE format\nOut of memory\nNo space left on device\nerr:dsound: init")
        self.assertEqual(set(r["categories"]),{"architecture","memory","storage","audio"})
    def test_bounded_output(self):
        r=classify("Out of memory\n"*20)
        self.assertEqual(r["categories"]["memory"]["count"],20)
        self.assertEqual(len(r["categories"]["memory"]["first_lines"]),10)
        with self.assertRaises(ValueError):classify("x"*(MAX_BYTES+1))
