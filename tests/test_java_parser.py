"""Run JVM parser fixtures without Android or original assets."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "android-app/app/src/main/java/br/guimax/alienport"

class JavaParserTests(unittest.TestCase):
    def test_fixtures(self):
        home = os.environ.get("JAVA_HOME")
        suffix = ".exe" if os.name == "nt" else ""
        javac = shutil.which("javac") or (str(Path(home) / "bin" / ("javac" + suffix)) if home else None)
        java = shutil.which("java") or (str(Path(home) / "bin" / ("java" + suffix)) if home else None)
        self.assertTrue(javac and java, "Java JDK required for parser fixtures")
        sources = [str(SRC / n) for n in ("SourceFiles.java", "BspMetadata.java", "BspTextures.java", "VtfPreview.java", "BspCollision.java", "PropPreview.java", "PropInstances.java", "BspLightmaps.java", "ViewFrustum.java", "SpatialGrid.java", "FloorSurface.java", "ActorMotion.java", "ActorPreview.java", "NpcPreview.java", "CombatPreview.java", "NpcNavigation.java", "MapEventRuntime.java")]
        sources.extend(str(ROOT / "tests/java" / n) for n in ("SourceFilesTest.java", "BspMetadataTest.java", "BspCollisionTest.java", "PropPreviewTest.java", "PropInstancesTest.java", "BspLightmapsTest.java", "SpatialGridTest.java", "ActorMotionTest.java", "ActorPreviewTest.java", "NpcPreviewTest.java", "NpcMapTest.java", "CombatPreviewTest.java", "NpcNavigationTest.java", "MapEventRuntimeTest.java"))
        with tempfile.TemporaryDirectory() as out:
            subprocess.run([javac, "-encoding", "UTF-8", "-d", out, *sources], check=True, timeout=60)
            for name in ("SourceFilesTest", "br.guimax.alienport.BspMetadataTest", "br.guimax.alienport.BspCollisionTest", "br.guimax.alienport.PropPreviewTest", "br.guimax.alienport.PropInstancesTest", "br.guimax.alienport.BspLightmapsTest", "br.guimax.alienport.SpatialGridTest", "br.guimax.alienport.ActorMotionTest", "br.guimax.alienport.ActorPreviewTest", "br.guimax.alienport.NpcPreviewTest", "br.guimax.alienport.CombatPreviewTest", "br.guimax.alienport.NpcNavigationTest", "br.guimax.alienport.MapEventRuntimeTest"):
                subprocess.run([java, "-cp", out, name], check=True, timeout=30)
            if os.name == "nt":
                game = Path(os.environ.get("PROGRAMFILES(X86)", r"C:\Program Files (x86)")) / "Steam/steamapps/common/Alien Swarm Reactive Drop/reactivedrop/maps"
                maps = [str(game / name) for name in ("rd-res1forestentrance.bsp", "asi-jac1-landingbay_01.bsp") if (game / name).is_file()]
                if maps:
                    subprocess.run([java, "-cp", out, "br.guimax.alienport.NpcMapTest", *maps], check=True, timeout=60)

if __name__ == "__main__":
    unittest.main()
