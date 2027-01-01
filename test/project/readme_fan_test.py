"""Stable README fan: exact inputs, paired themes, data-only gate and failure isolation."""
import hashlib
from html.parser import HTMLParser
import json
import os
import re
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/screenshots'))
import readme_fan as fan
import pack

MEDIA = 'https://raw.githubusercontent.com/eugggeneee/journal/screenshots/pack/stable/'


class Pictures(HTMLParser):
    def __init__(self):
        super().__init__()
        self.pairs = []
        self.current = None
    def handle_starttag(self, tag, attrs):
        if tag == 'picture':
            self.current = []
        elif tag in ('source', 'img') and self.current is not None:
            self.current.append((tag, dict(attrs)))
    def handle_endtag(self, tag):
        if tag == 'picture':
            self.pairs.append(self.current)
            self.current = None


class ReadmeFanTest(unittest.TestCase):
    def test_selected_theme_pair_location_and_no_disclosure(self):
        readme = (ROOT / 'README.md').read_text(encoding='utf-8')
        note = '> Неофициальное приложение. Расписание берётся с общедоступной страницы сайта колледжа и может отличаться от актуального.'
        section = readme.split(note, 1)[1].split('## Возможности', 1)[0]
        self.assertIn('media="(prefers-color-scheme: dark)" srcset="' + MEDIA + 'mockups/journal-fan-dark.webp"', section)
        self.assertIn('media="(prefers-color-scheme: light)" srcset="' + MEDIA + 'mockups/journal-fan-light.webp"', section)
        self.assertIn('src="' + MEDIA + 'mockups/journal-fan-light.webp" width="820" alt="Journal:', section)
        self.assertEqual(section.count('<img '), 1)
        for forbidden in ('<details', '<script', '<style', 'onmouseover', 'style=', '<iframe', '/pack/beta/', 'assets/readme/journal-fan'):
            self.assertNotIn(forbidden, section)
        self.assertEqual(readme.count('journal-fan-dark.webp'), 1)
        self.assertEqual(readme.count('journal-fan-light.webp'), 2)

    def test_every_visible_screenshot_uses_matching_stable_theme_and_frame(self):
        section = (ROOT / 'README.md').read_text().split('## Скриншоты интерфейса', 1)[1].split('## Установка', 1)[0]
        parser = Pictures()
        parser.feed(section)
        self.assertEqual(len(parser.pairs), 3)
        for pair, scene in zip(parser.pairs, ('home-default', 'schedule', 'grades'), strict=True):
            self.assertEqual([tag for tag, _ in pair], ['source', 'source', 'img'])
            for (_, data), mode in zip(pair[:2], ('dark', 'light'), strict=True):
                self.assertEqual(data['media'], f'(prefers-color-scheme: {mode})')
                self.assertEqual(data['srcset'], MEDIA + f'ios/{mode}/{scene}-framed-{mode}.webp')
            self.assertEqual(pair[2][1]['src'], MEDIA + f'ios/light/{scene}-framed-light.webp')
            self.assertTrue(pair[2][1]['alt'])
        self.assertEqual(section.count('<img '), 3)
        rows = [row for row in re.findall(r'<p align="center">(.*?)</p>', section, re.S)
                if '<picture>' in row]
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0].count('<picture>'), 3)
        self.assertNotIn('/pack/beta/ios/', section)
        for tag in ('<script', '<style', 'style=', '<iframe'):
            self.assertNotIn(tag, section)

    def test_selected_original_navigation_line(self):
        readme = (ROOT / 'README.md').read_text(encoding='utf-8')
        line = '[Скачать](#установка) · [Интерфейс](#скриншоты-интерфейса) · [Возможности](#возможности) · [Документация](#разработка)'
        header = readme.split('> [!NOTE]', 1)[0].split('<!-- release-badges:end -->', 1)[1]
        self.assertEqual(header.strip(), line + '\n\n</div>')


    def fixture(self, root):
        tag, commit = 'v9.9.9', 'a' * 40
        manifest = {'channel': 'stable', 'tag': tag, 'commit': commit, 'group': '0000',
                    'devices': {'ios': {'model': 'iPhone 17', 'environment': 'iOS Simulator',
                                       'width': 1206, 'height': 2622, 'os': '26.2'}},
                    'scenes': list(fan.SCENES), 'files': {}}
        build = {'version': tag[1:], 'buildNumber': '123', 'commit': commit,
                 'rebuiltAt': '2026-01-01T00:00:00+00:00'}
        (root / 'build.json').write_text(json.dumps(build))
        manifest['buildSHA256'] = fan.digest((root / 'build.json').read_bytes())
        for mode, color in [('light', (220, 210, 230)), ('dark', (20, 32, 55))]:
            frame = Image.new('RGBA', (782, 1568))
            draw = ImageDraw.Draw(frame)
            draw.rectangle((12, 12, 770, 1556), fill=(*color, 255))
            draw.rectangle((42, 42, 740, 1526), fill=(0, 0, 0, 0))
            rel = f'frames/iphone-{mode}.png'
            (root / rel).parent.mkdir(parents=True, exist_ok=True)
            frame.save(root / rel)
            manifest['files'][rel] = fan.digest((root / rel).read_bytes())
            for index, scene in enumerate(fan.SCENES):
                rel = f'ios/{mode}/{scene}-raw.webp'
                (root / rel).parent.mkdir(parents=True, exist_ok=True)
                Image.new('RGB', (1206, 2622), (color[0], color[1] + index, color[2])).save(root / rel, format='WEBP', lossless=True, method=0)
                manifest['files'][rel] = fan.digest((root / rel).read_bytes())
        return manifest

    def test_stable_generation_and_exact_byte_gate(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            manifest = self.fixture(root)
            tag, commit = manifest['tag'], manifest['commit']
            with patch.dict(os.environ, {'CHANNEL': 'stable'}):
                self.assertEqual(pack.media_names(list(fan.SCENES)) & fan.FILES, fan.FILES)
            with patch.dict(os.environ, {'CHANNEL': 'beta'}):
                self.assertFalse(pack.media_names(list(fan.SCENES)) & fan.FILES)
            with self.assertRaisesRegex(ValueError, 'released stable'):
                fan.generate(root, manifest, 'v9.9.9-beta.1', commit)
            wrong = {**manifest, 'channel': 'beta'}
            with self.assertRaisesRegex(ValueError, 'different release'):
                fan.generate(root, wrong, tag, commit)
            path = root / 'ios/dark/home-default-raw.webp'
            original = path.read_bytes()
            path.unlink()
            with self.assertRaises(FileNotFoundError):
                fan.generate(root, manifest, tag, commit)
            self.assertFalse(any((root / name).exists() for name in fan.FILES))
            path.write_bytes(original + b'corrupt')
            with self.assertRaisesRegex(ValueError, 'Unexpected image bytes'):
                fan.generate(root, manifest, tag, commit)
            self.assertFalse(any((root / name).exists() for name in fan.FILES))
            path.write_bytes(original)
            added = fan.generate(root, manifest, tag, commit)
            self.assertEqual(set(added), fan.FILES)
            manifest['files'].update(added)
            self.assertTrue(fan.validate(root, manifest, tag, commit))
            self.assertFalse(fan.validate(root, manifest, 'v9.9.8', commit))
            self.assertFalse(fan.validate(root, manifest, tag, 'b' * 40))
            self.assertFalse(fan.validate(root, {**manifest, 'channel': 'beta'}, tag, commit))
            proof = fan.read_json(root / fan.PROVENANCE)
            self.assertEqual(set(proof['sources']), fan.input_names())
            self.assertEqual(proof['buildNumber'], '123')
            hashes = []
            for rel in fan.OUTPUTS:
                data = (root / rel).read_bytes()
                hashes.append(hashlib.sha256(data).hexdigest())
                with Image.open(root / rel) as im:
                    self.assertEqual((im.format, im.mode, im.size), ('WEBP', 'RGBA', fan.SIZE))
                    self.assertEqual(im.getchannel('A').getextrema(), (0, 255))
                    self.assertEqual(im.getpixel((0, 0))[3], 0)
                    bounds = im.getchannel('A').getbbox()
                    self.assertTrue(all((bounds[0] > 0, bounds[1] > 0, bounds[2] < im.width, bounds[3] < im.height)))
            self.assertEqual(len(set(hashes)), 2)
            with self.assertRaisesRegex(ValueError, 'overwrite'):
                fan.generate(root, manifest, tag, commit)
            proof['tag'] = 'v8.8.8'
            (root / fan.PROVENANCE).write_text(json.dumps(proof))
            manifest['files'][fan.PROVENANCE] = fan.digest((root / fan.PROVENANCE).read_bytes())
            self.assertFalse(fan.validate(root, manifest, tag, commit))

    def test_no_renderer_imported_on_publication_path(self):
        # The publication gate checks only hash-bound evidence; the renderer was
        # run on the trusted read-only gallery worker.
        source = (ROOT / 'scripts/screenshots/readme_fan.py').read_text()
        self.assertNotIn('\nfrom PIL', source)
        self.assertNotIn('\nimport PIL', source)

if __name__ == '__main__':
    unittest.main()
