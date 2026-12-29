"""Integrity checks for the owner-selected, GitHub-theme-aware README fan."""
import copy
import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('render_fan', ROOT / 'scripts/readme/render_fan.py')
fan = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(fan)
ASSETS = ROOT / 'assets/readme'


class ReadmeFanTest(unittest.TestCase):
    def test_selected_theme_pair_location_and_no_disclosure(self):
        readme = (ROOT / 'README.md').read_text(encoding='utf-8')
        note = '> Неофициальное приложение. Расписание берётся с общедоступной страницы сайта колледжа и может отличаться от актуального.'
        section = readme.split(note, 1)[1].split('## Возможности', 1)[0]
        self.assertIn('<picture>', section)
        self.assertIn('media="(prefers-color-scheme: dark)" srcset="assets/readme/journal-fan-dark.webp"', section)
        self.assertIn('media="(prefers-color-scheme: light)" srcset="assets/readme/journal-fan-light.webp"', section)
        self.assertIn('src="assets/readme/journal-fan-light.webp" width="820" alt="Journal:', section)
        self.assertEqual(section.count('<img '), 1)
        for forbidden in ('<details', '<script', '<style', 'onmouseover', 'style=', '<iframe'):
            self.assertNotIn(forbidden, section)
        self.assertEqual(readme.count('journal-fan-dark.webp'), 1)
        self.assertEqual(readme.count('journal-fan-light.webp'), 2)

    def test_committed_assets_match_verified_provenance(self):
        p = fan.read_json(ASSETS / 'journal-fan-provenance.json')
        self.assertEqual(p['schema'], 'journal-readme-fan-v1')
        self.assertRegex(p['tag'], fan.TAG)
        for key in ('source', 'recipe', 'galleryRevision'):
            self.assertRegex(p[key], fan.SHA)
        self.assertRegex(p['releaseKey'], fan.DIGEST)
        self.assertEqual(p['device']['environment'], 'iOS Simulator')
        self.assertEqual(p['device']['model'], 'iPhone 17')
        self.assertEqual(p['layout'], 'whole-journal')
        self.assertEqual(p['scenes'], list(fan.SCENES))
        self.assertEqual(p['outputSize'], list(fan.SIZE))
        self.assertEqual(p['themes'], {'light': 'standard-light / white frame', 'dark': 'standard-dark / black frame'})
        prefix = f'app-screens/releases/{p["tag"]}/{p["releaseKey"]}/ios/portrait'
        expected = {f'{prefix}/{mode}/{scene}.png' for mode in fan.MODES for scene in fan.SCENES}
        expected |= {f'pack/beta/frames/iphone-{mode}.png' for mode in fan.MODES}
        self.assertEqual(set(p['sources']), expected)
        for sha in p['sources'].values():
            self.assertRegex(sha, fan.DIGEST)
        self.assertEqual(p['nativeCapture']['path'], prefix + '/capture.json')
        self.assertEqual(p['framePack']['path'], 'pack/beta/manifest.json')
        for mode in fan.MODES:
            name = f'journal-fan-{mode}.webp'
            file = ASSETS / name
            data = file.read_bytes()
            self.assertEqual(p['outputs'][name], {'sha256': hashlib.sha256(data).hexdigest(), 'bytes': len(data)})
            self.assertLess(len(data), 400_000)
            with Image.open(file) as im:
                self.assertEqual((im.format, im.mode, im.size), ('WEBP', 'RGBA', fan.SIZE))
                self.assertEqual(im.getchannel('A').getextrema(), (0, 255))
                self.assertEqual(im.getpixel((0, 0))[3], 0)
                bounds = im.getchannel('A').getbbox()
                self.assertTrue(all((bounds[0] > 0, bounds[1] > 0, bounds[2] < im.width, bounds[3] < im.height)))
        self.assertNotEqual(p['outputs']['journal-fan-light.webp']['sha256'], p['outputs']['journal-fan-dark.webp']['sha256'])

    def test_invalid_or_mismatched_source_refuses_without_output(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            cap, pack = root / 'capture', root / 'pack'
            cap.mkdir(); pack.mkdir()
            capture = {'tag': 'v1.1.1-beta.27', 'source': 'a' * 40, 'recipe': 'b' * 40, 'releaseKey': 'c' * 64,
                       'schema': 'journal-app-originals-v1', 'scope': 'full', 'profile': 'portrait',
                       'device': {'environment': 'iOS Simulator', 'model': 'iPhone 17'}, 'files': {}}
            (cap / 'capture.json').write_text(json.dumps(capture))
            (pack / 'manifest.json').write_text(json.dumps({'channel': 'beta', 'tag': 'v1.1.1-beta.26', 'commit': 'a' * 40}))
            with self.assertRaisesRegex(ValueError, 'different release'):
                fan.prepare(cap, pack, 'e' * 40, root / 'out')
            self.assertFalse((root / 'out').exists())
            capture['scope'] = 'smoke'
            (cap / 'capture.json').write_text(json.dumps(capture))
            with self.assertRaisesRegex(ValueError, 'complete native'):
                fan.prepare(cap, pack, 'e' * 40, root / 'out')
            self.assertFalse((root / 'out').exists())

    def test_image_verification_and_projective_geometry(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / 'screen.png'
            Image.new('RGBA', (1206, 2622), (24, 50, 90, 255)).save(p)
            h = fan.digest(p.read_bytes())
            with self.assertRaisesRegex(ValueError, 'Unexpected image bytes'):
                fan.verified_image(p, '0' * 64, screenshot=True)
            im = fan.verified_image(p, h, screenshot=True)
            self.assertEqual(im.size, (1206, 2622))
            small = im.resize((100, 220))
            for yaw in (-.3, .3, 0):
                result = fan.perspective(small, yaw)
                self.assertEqual(result.size, small.size)
                self.assertEqual(result.getpixel((50, 110)), (24, 50, 90, 255))


if __name__ == '__main__':
    unittest.main()
