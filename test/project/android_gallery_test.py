"""Parity of the two published galleries and exact Android wide viewports."""
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT / 'scripts/screenshots'))

import android_app
import android_gallery
import app_capture
import pack


class PixelGalleryTest(unittest.TestCase):
    def test_symmetric_native_plan_and_public_catalog(self):
        plan = {k:app_capture.required(ROOT,k,False) for k in app_capture.DIRS}
        self.assertEqual(plan['android'],plan['portrait'])
        self.assertEqual(plan['pixel'],plan['iphone'])
        self.assertEqual(plan['tablet'],plan['ipad'])
        self.assertEqual(len(plan['tablet']),10)
        self.assertFalse(any('widget' in name.lower() for group in plan.values() for name in group))
        scenes = pack.names(json.loads((ROOT/'assets/icons/icons.json').read_text()))
        files = android_gallery.inventory(scenes,True)
        self.assertEqual({name[4:] for name in pack.media_names(scenes) if name.startswith('ios/')},
                         {name for name in files if name.startswith(('dark/','light/'))})
        self.assertEqual(len([name for name in files if name.startswith('mockups/')]),15)
        self.assertEqual(len([name for name in files if name.endswith('.png')]),14)

    def test_landscape_measures_device_before_capture(self):
        with tempfile.TemporaryDirectory() as work:
            target = Path(work)/'journal_landscape_test.dart'
            android_app.prepare_wide(target)
            fixture = target.read_text()
            self.assertNotIn('await calibrate',fixture)
            self.assertIn('DeviceOrientation.landscapeLeft',fixture)
            self.assertIn('tester.view.devicePixelRatio',fixture)
            self.assertIn("await shot(mode, 'teacher-schedule')",fixture)
        for size in app_capture.ANDROID_WIDE.values():
            headers = {'x-journal-view':'%dx%d'%size,android_app.DPR_HEADER:'2.0'}
            self.assertEqual(android_app.wide_metrics(headers,size)['widthPixels'],size[0])
            with self.assertRaises(ValueError):
                android_app.wide_metrics(headers,size[::-1])
        android_app.wide_settings('Physical density: 320',True)
        with self.assertRaises(ValueError):
            android_app.wide_settings('Physical density: 420',True)

    @unittest.skipUnless(importlib.util.find_spec('PIL'),'Pillow required for device frames')
    def test_tablet_finishes_preserve_original_aperture_and_camera(self):
        import pixel_tablet
        from PIL import Image
        source = Image.new('RGB',(2560,1600),'blue')
        source.putpixel((410,411),(121,148,169))
        reference = pixel_tablet.shell('porcelain')
        for finish in pixel_tablet.FINISHES:
            shell = pixel_tablet.shell(finish)
            self.assertEqual(shell.size,(2798,1837))
            self.assertEqual(shell.getchannel('A').tobytes(),reference.getchannel('A').tobytes())
            self.assertEqual(shell.getpixel((1399,54)),reference.getpixel((1399,54)))
            self.assertEqual(shell.getpixel((500,500))[3],0)
            image = pixel_tablet.framed(source,finish)
            self.assertEqual(image.getpixel((529,528)),(121,148,169,255))
        with self.assertRaises(ValueError):
            pixel_tablet.framed(Image.new('RGB',(2360,1640)),'rose')
