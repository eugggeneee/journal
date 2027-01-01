"""Regression: short static H.264 media can contain only one real sample.

These synthetic test inputs are local test fixtures, not a simulator capture.
"""
from contextlib import redirect_stdout
import io
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path[:0]=[str(ROOT/'scripts/video'),str(ROOT/'scripts/screenshots')]
import video_orientation as o
try:
    from PIL import Image,ImageDraw
except ImportError:
    Image=None


class CalibrationImage(unittest.TestCase):
    def test_explicit_error_when_ffmpeg_returns_zero_without_a_png(self):
        with tempfile.TemporaryDirectory() as tmp:
            path=Path(tmp)/'calibration.mp4';path.write_bytes(b'nonempty input fixture')
            out=Path(tmp)/'raw.png'
            with patch.object(o.subprocess,'run') as run:
                with self.assertRaisesRegex(ValueError,'FFmpeg produced no calibration PNG: .*raw.png from .*calibration.mp4'):
                    o.frame(path,out)
                self.assertIn('-xerror',run.call_args.args[0])
                self.assertIn('-noautorotate',run.call_args.args[0])
                self.assertNotIn('-ss',run.call_args.args[0])
                self.assertEqual(run.call_args.args[0][-5:],['-map','0:v:0','-frames:v','1',str(out)])
            with patch.object(o.subprocess,'run',side_effect=lambda *a,**k: out.write_bytes(b'not a png')):
                with self.assertRaisesRegex(ValueError,'Invalid calibration PNG: .*raw.png'):
                    o.frame(path,out,raw=False)
            with self.assertRaisesRegex(ValueError,'Duplicate calibration frame output'):
                o.frame(path,out)
            path.unlink()
            with self.assertRaisesRegex(ValueError,'Missing/empty calibration recording: .*calibration.mp4'):
                o.stream(path,calibration=True)

    @unittest.skipUnless(Image is not None and shutil.which('ffmpeg') and shutil.which('ffprobe'),
                         'Actual FFmpeg/Pillow unavailable')
    def test_single_subsecond_sample_decodes_and_remuxes_the_same_packets(self):
        from frame_orientation import MARKS,NativeFrame
        with tempfile.TemporaryDirectory() as tmp:
            folder=Path(tmp);recording=folder/'calibration.mp4'
            target=(320,160)
            probe=Image.new('RGB',target);draw=ImageDraw.Draw(probe)
            for i,color in enumerate(MARKS):
                x=(i%2)*(target[0]//2);y=(i//2)*(target[1]//2)
                draw.rectangle((x,y,x+target[0]//2-1,y+target[1]//2-1),fill=color)
            original=folder/'synthetic-test.png'
            probe.transpose(Image.Transpose.ROTATE_270).save(original)
            subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-framerate','25','-i',str(original),
                '-frames:v','1','-c:v','libx264','-pix_fmt','yuv420p',str(recording)],check=True,timeout=30)
            legacy=folder/'legacy.png'
            result=subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-noautorotate','-i',str(recording),
                '-ss','1','-frames:v','1',str(legacy)],capture_output=True,timeout=30)
            # Tested FFmpeg returns zero with no image; newer versions may
            # explicitly error, but cannot provide a sample after the end.
            self.assertFalse(legacy.exists())
            print('Legacy extraction: returncode='+str(result.returncode)+', PNG absent',flush=True)
            log=io.StringIO()
            with redirect_stdout(log):
                size,rotation=o.stream(recording,calibration=True)
            self.assertEqual((size,rotation),((160,320),0))
            self.assertIn("decodedFrames='1'",log.getvalue())
            self.assertIn("duration='0.040000'",log.getvalue())
            print(log.getvalue(),end='')
            raw=folder/'raw.png';o.frame(recording,raw)
            witness=NativeFrame(target,verify_display_edges=True);witness.calibrate(raw)
            self.assertEqual(witness.rotation,Image.Transpose.ROTATE_90)
            before=o.packet_hash(recording)
            receipt={'rawSize':list(size),'rotationDegrees':90}
            metadata=o.normalize(recording,receipt)
            self.assertTrue(metadata['containerOrientationChanged'])
            self.assertEqual(metadata['nativePacketSHA256'],before)
            self.assertEqual(o.packet_hash(recording),before)
            shown=folder/'shown.png';o.frame(recording,shown,raw=False)
            confirmed=NativeFrame(target,verify_display_edges=True);confirmed.calibrate(shown)
            self.assertIsNone(confirmed.rotation)
            self.assertEqual(confirmed.raw_size,target)


if __name__=='__main__': unittest.main()
