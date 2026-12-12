import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts/screenshots'))

from landscape_spec import (COMPACT_MODE, COMPACT_POSTER, COMPACT_SCENES, MODES,
                            PROFILES, compact_landscape_media, device, landscape_media)
import pack

try:
    from PIL import Image
    from landscape import framed, ipad_layers, iphone_layers
except ModuleNotFoundError:
    Image = None


class LandscapeContractTest(unittest.TestCase):
    def test_device_contract_and_output_names(self):
        self.assertEqual(device('ipad'), {
            'environment': 'iOS Simulator', 'model': 'iPad (A16)', 'os': '26.2',
            'width': 2360, 'height': 1640, 'orientation': 'landscapeRight',
        })
        self.assertEqual(device('iphone')['model'], 'iPhone 17')
        self.assertEqual(len(landscape_media()), 46)
        with patch.object(pack, 'LANDSCAPE', False):
            portrait = pack.media_names(['example'])
            self.assertEqual(set(pack.all_devices()), {'ios'})
        with patch.object(pack, 'LANDSCAPE', True):
            added = pack.media_names(['example']) - portrait
            self.assertEqual(added, compact_landscape_media())
            self.assertEqual(len(added), 10)
            self.assertEqual({name for name in added if name.startswith('mockups/')}, {COMPACT_POSTER})
            self.assertFalse(any(name.startswith('ios-landscape/') for name in added))
            self.assertEqual(set(pack.all_devices()), {'ios', 'iphone-landscape', 'ipad-landscape'})
        self.assertEqual(set(COMPACT_SCENES), set(PROFILES))
        self.assertEqual(COMPACT_MODE, 'dark')
        proof = {'mode': COMPACT_MODE, 'captures': {model: {'scene': scene, 'sha256': 'a'*64}
                                                     for model, scene in COMPACT_SCENES.items()}}
        self.assertTrue(pack.compact_provenance(proof))
        proof['captures']['ipad']['scene'] = 'grades'
        self.assertFalse(pack.compact_provenance(proof))

    @unittest.skipIf(Image is None, 'Pillow is required for frame geometry')
    def test_frames_keep_real_native_panels_and_transparent_edges(self):
        for model in PROFILES:
            width, height = (device(model)[key] for key in ('width', 'height'))
            for mode in MODES:
                with self.subTest(model=model, mode=mode):
                    shell, mask, (left, top) = (ipad_layers if model == 'ipad' else iphone_layers)(mode)
                    y = top + height//2
                    self.assertEqual(shell.getpixel((0,0))[3], 0)
                    self.assertEqual(mask.getpixel((left + width//2,y)), 255)
                    self.assertEqual(shell.getpixel((left + width//2,y))[3], 0)
                    tint = (181, 77, 201)
                    result = framed(Image.new('RGB',(width,height),tint), model, mode)
                    self.assertEqual(result.getpixel((left+width//2,y)), (*tint,255))
                    self.assertEqual(result.getpixel((0,0))[3], 0)
                    if model == 'ipad':
                        # Aperture is physically inset by the A16 bezel on all sides.
                        self.assertEqual(shell.getpixel((left-2,y))[3], 255)
                        self.assertEqual(shell.getpixel((left+width+1,y))[3], 255)
                    else:
                        # Rotation puts the established Dynamic Island on the left.
                        self.assertLess(mask.getpixel((left+92,y)), 128)
                        self.assertEqual(mask.getpixel((left+width-92,y)), 255)
                    with self.assertRaises(ValueError):
                        framed(Image.new('RGB',(height,width)), model, mode)


if __name__ == '__main__':
    unittest.main()
