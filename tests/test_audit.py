import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "tools" / "audit_sdk.py"

class AuditTest(unittest.TestCase):
    def test_inventory(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "sample.cpp").write_text("#include <windows.h>\nCreateInterface();\n", encoding="utf-8")
            (root / "sample.lib").touch()
            (root / "sample.vcxproj").touch()
            result = subprocess.run([sys.executable, str(SCRIPT), tmp], check=True, capture_output=True, text=True)
            report = json.loads(result.stdout)
            self.assertEqual(report["matches"]["windows"], [{"file":"sample.cpp","line":1}])
            self.assertEqual(report["matches"]["interfaces"], [{"file":"sample.cpp","line":2}])
            self.assertIn("sample.lib", report["binaries"])
            self.assertIn("sample.vcxproj", report["build_files"])

if __name__ == "__main__":
    unittest.main()
