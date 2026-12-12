import sys
import tempfile
import unittest
from pathlib import Path

try:
    from PIL import Image, ImageDraw
except ImportError:
    Image = None

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts' / 'screenshots'))


@unittest.skipIf(Image is None, 'Pillow is required for native frame tests')
class NativeFrameOrientationTest(unittest.TestCase):
    def test_proof_and_lossless_normalization(self):
        from frame_orientation import MARKS, POSITIONS, NativeFrame

        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'frame.png'
            for size in [(2622, 1206), (2360, 1640)]:
                width, height = size
                probe = Image.new('RGB', size)
                draw = ImageDraw.Draw(probe)
                for (x,y), color in zip(POSITIONS, MARKS):
                    px, py = round(x*(width-1)), round(y*(height-1))
                    draw.rectangle((px-48, py-48, px+48, py+48), fill=color)
                for rotation in (None, Image.Transpose.ROTATE_90, Image.Transpose.ROTATE_270):
                    with self.subTest(size=size, rotation=rotation):
                        def write(image):
                            (image if rotation is None else image.transpose(rotation)).save(path)
                        detector = NativeFrame(size)
                        detector.confirm_view(f'{width}x{height}')
                        with self.assertRaises(ValueError):
                            detector.confirm_view(f'{height}x{width}')
                        write(probe)
                        detector.calibrate(path)
                        scene = Image.new('RGB', size)
                        scene.putpixel((20,30), (10,20,30))
                        write(scene)
                        detector.normalize(path)
                        with Image.open(path) as output:
                            self.assertEqual(output.tobytes(), scene.tobytes())
                        write(Image.new('RGB', size, 'white'))
                        with self.assertRaises(ValueError):
                            NativeFrame(size).calibrate(path)

    def test_probe_retries_transient_compositor_frame(self):
        from unittest.mock import patch
        from frame_orientation import MARKS, NativeFrame

        with tempfile.TemporaryDirectory() as tmp:
            target = (2622, 1206)
            path = Path(tmp) / 'probe.png'
            frame = Image.new('RGB', target)
            draw = ImageDraw.Draw(frame)
            for i, rgba in enumerate(MARKS):
                x = (i % 2) * (target[0] // 2)
                y = (i // 2) * (target[1] // 2)
                draw.rectangle((x, y, x + target[0] // 2 - 1, y + target[1] // 2 - 1),
                               fill=rgba)
            attempts = iter([Image.new('RGB', target), frame])
            detector = NativeFrame(target)
            with patch('frame_orientation.time.sleep'):
                detector.capture_probe(path, lambda: next(attempts).save(path))
                self.assertFalse(path.exists())
                with self.assertRaisesRegex(ValueError, 'did not converge'):
                    detector.capture_probe(path, lambda: Image.new('RGB', target).save(path))
                self.assertTrue(path.exists())

    def test_ipad_proof_rejects_app_window_inside_portrait_springboard(self):
        from frame_orientation import MARKS, POSITIONS, NativeFrame

        with tempfile.TemporaryDirectory() as tmp:
            target = (2360, 1640)
            path = Path(tmp) / 'nested-window.png'
            frame = Image.new('RGB', target)
            draw = ImageDraw.Draw(frame)
            for (x, y), color in zip(POSITIONS, MARKS):
                px, py = round(x * (target[0] - 1)), round(y * (target[1] - 1))
                draw.rectangle((px - 32, py - 32, px + 32, py + 32), fill=color)
            frame.save(path)
            NativeFrame(target).calibrate(path)
            with self.assertRaisesRegex(ValueError, 'Could not prove native orientation'):
                NativeFrame(target, verify_display_edges=True).calibrate(path)
