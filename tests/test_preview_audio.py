import io
import sys
from pathlib import Path
import tempfile
import unittest
import wave

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"tools"))
from collect_preview_audio import valid_pcm,stage_audio

class PreviewAudioTest(unittest.TestCase):
    def test_stage_bounded_pcm(self):
        raw=io.BytesIO()
        with wave.open(raw,"wb") as f:
            f.setnchannels(1);f.setsampwidth(2);f.setframerate(22050)
            f.writeframes(bytes(400))
        pcm=raw.getvalue()
        self.assertTrue(valid_pcm(pcm))
        self.assertFalse(valid_pcm(pcm[:-10]))
        self.assertFalse(valid_pcm(b"invalid"))
        with tempfile.TemporaryDirectory() as tmp:
            p=Path(tmp)
            report=stage_audio(p,lambda name:pcm if name.endswith("concrete1.wav") else None)
            self.assertEqual(report,{"marine":1,"drone":0})
            self.assertEqual((p/"preview_audio/marine0.wav").read_bytes(),pcm)

    def test_combat_samples_opt_in(self):
        raw=io.BytesIO()
        with wave.open(raw,"wb") as f:
            f.setnchannels(1);f.setsampwidth(2);f.setframerate(22050)
            f.writeframes(bytes(400))
        pcm=raw.getvalue()
        with tempfile.TemporaryDirectory() as tmp:
            p=Path(tmp)
            report=stage_audio(p,lambda name:pcm if name.endswith(("singleshot.wav","attack01.wav","death01.wav")) else None,combat=True)
            self.assertEqual(report,{"marine":0,"drone":0,"shot":1,"reload":0,"attack":1,"death":1})
            self.assertEqual((p/"preview_audio/shot0.wav").read_bytes(),pcm)
            self.assertEqual((p/"preview_audio/death0.wav").read_bytes(),pcm)
