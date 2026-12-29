import hashlib
import importlib.util
import json
import re
import tempfile
import unittest
from pathlib import Path
from xml.etree import ElementTree

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('release_badges', ROOT / 'scripts/readme/release_badges.py')
badges = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(badges)


def release(tag, *, prerelease=True, draft=False):
    return {'tag_name': tag, 'prerelease': prerelease, 'draft': draft}


class ReleaseBadgesTest(unittest.TestCase):
    def test_numeric_beta_order_and_published_only(self):
        releases = [
            release('v1.0.4-beta.9'), release('v1.0.4-beta.12'),
            release('v1.0.5-beta.1', draft=True), release('v1.0.4-rc.3'),
            release('v1.0.5-beta.3', prerelease=False),
            release('v1.0.3-beta.100'),
        ]
        self.assertEqual(badges.beta_tag(releases), 'v1.0.4-beta.12')
        self.assertEqual(badges.beta_tag(releases + [release('v1.0.5-beta.1')]), 'v1.0.5-beta.1')

    def test_stable_and_svg_validation(self):
        self.assertEqual(badges.stable_tag(release('v1.0.3.a2', prerelease=False)), 'v1.0.3.a2')
        with self.assertRaises(ValueError):
            badges.stable_tag(release('v1.0.3'))
        with self.assertRaises(ValueError):
            badges.svg('beta', '"><script>')

    def test_render_updates_links_and_assets_but_nothing_else(self):
        for selected in ('v1.0.4-beta.12', 'v1.20.20-beta.123'):
            with tempfile.TemporaryDirectory() as d:
                p = Path(d)
                readme = p / 'README.md'
                readme.write_text(f'BEFORE\n{badges.START}\nold\n{badges.END}\nAFTER\n', encoding='utf-8')
                badges.render(p, 'owner/repo', 'v1.0.3', selected)
                first = readme.read_bytes()
                badges.render(p, 'owner/repo', 'v1.0.3', selected)
                self.assertEqual(first, readme.read_bytes())
                text = first.decode()
                self.assertTrue(text.startswith('BEFORE\n'))
                self.assertTrue(text.endswith('\nAFTER\n'))
                for channel, tag in (('stable', 'v1.0.3'), ('beta', selected)):
                    self.assertIn(f'/releases/tag/{tag}', text)
                    node = ElementTree.parse(p / f'assets/readme/{channel}.svg').getroot()
                    self.assertEqual(node.attrib['height'], str(badges.COMPACT_HEIGHT))
                    self.assertEqual(node.findall('{*}text')[-1].text, tag)

    def test_refresh_keeps_two_release_badges_and_five_useful_theme_badges(self):
        tags = {'stable': 'v1.0.3', 'beta': 'v1.0.4-beta.18'}
        official = badges.readme_block('eugggeneee/journal', tags)
        self.assertEqual(official.count('<a href='), 7)
        self.assertEqual(official.count('<picture>'), 7)
        self.assertEqual(official.count('<p>'), 2)
        self.assertEqual(official.count('<img src='), 7)
        self.assertIn('/releases/tag/v1.0.3', official)
        self.assertIn('/releases/tag/v1.0.4-beta.18', official)
        self.assertIn('src="assets/readme/stable.svg"', official)
        self.assertIn('src="assets/readme/beta.svg"', official)
        self.assertNotIn('  <br>', official)
        self.assertEqual({p.name for p in (ROOT / 'assets/readme').iterdir()}, {'stable.svg', 'beta.svg', 'ios-icon.png', 'ios-icon-dark.png', 'ios-icon-provenance.json', 'journal-fan-light.webp', 'journal-fan-dark.webp', 'journal-fan-provenance.json'})

    def test_long_tags_keep_every_character_and_fit(self):
        for channel, base, tail in [
            ('beta', 'v9999999.123456789.20-beta.', '1234567890' * 23),
            ('stable', 'v9999999.123456789.20.a', '1234567890' * 24),
        ]:
            tag = (base + tail)[:255]
            self.assertEqual(len(tag), 255)
            node = ElementTree.fromstring(badges.svg(channel, tag))
            w, h = (int(node.attrib[key]) for key in ('width', 'height'))
            self.assertLessEqual(w, badges.MAX_BADGE_WIDTH)
            rows = node.findall('.//{*}tspan')
            self.assertGreater(len(rows), 1)
            self.assertTrue(all(0 < int(row.get('y')) < h for row in rows))
            self.assertEqual(''.join(row.text for row in rows), tag[1:])
            self.assertIn(tag[1:], node.find('{*}title').text)
            tags = {'stable': 'v1.0.3', 'beta': 'v1.0.4-beta.13', channel: tag}
            block = badges.readme_block('owner/repo', tags)
            self.assertIn(tag[1:], block)
            self.assertIn(f'/releases/tag/{tag}', block)
            self.assertEqual(block.count('<br>'), 1)
            self.assertEqual(block.count('<a href='), 7)

    def test_compact_threshold_and_unbounded_numeric_order(self):
        for channel in ('stable', 'beta'):
            prefix = 'v1.0.' if channel == 'stable' else 'v1.0.4-beta.'
            max_glyphs = (badges.BASE_GLYPHS[channel]
                          + (badges.MAX_BADGE_WIDTH - badges.compact_width(channel, ''))
                          // badges.GLYPH_ADVANCE)
            tag = prefix + '9' * (max_glyphs - len(prefix) + 1)
            compact = ElementTree.fromstring(badges.svg(channel, tag))
            wrapped = ElementTree.fromstring(badges.svg(channel, tag + '0'))
            self.assertEqual(compact.get('height'), str(badges.COMPACT_HEIGHT))
            self.assertGreater(int(wrapped.get('height')), badges.COMPACT_HEIGHT)
        a = 'v1.0.4-beta.' + '9' * 4500
        b = 'v1.0.4-beta.1' + '0' * 4500
        self.assertEqual(badges.beta_tag([release(b), release(a)]), b)

    def test_flat_fallback_has_native_dimensions_and_exact_tag(self):
        for channel, tag in [('stable', 'v1.1.0'), ('beta', 'v1.1.1-beta.27')]:
            node = ElementTree.fromstring(badges.svg(channel, tag))
            self.assertEqual(node.get('height'), '20')
            self.assertLessEqual(int(node.get('width')), badges.MAX_BADGE_WIDTH)
            self.assertEqual(node.findall('{*}text')[-1].text, tag)
            self.assertIn('prefers-color-scheme:dark', node.find('{*}style').text)
            self.assertEqual(len(node.findall('.//{*}clipPath')), 1)

    def test_relief_material_has_no_perimeter_strokes_and_preserves_labels(self):
        for channel, tag in [('stable', 'v1.2.' + '9' * 180),
                             ('beta', 'v1.2.3-beta.' + '9' * 180)]:
            node = ElementTree.fromstring(badges.svg(channel, tag))
            self.assertEqual(node.get('role'), 'img')
            self.assertEqual(node.get('aria-labelledby'), 'badge-title')
            self.assertEqual(node.find('{*}title').text, badges.TITLES[channel] + ' ' + tag[1:])
            self.assertEqual(node.findall('{*}text')[0].text, badges.LABELS[channel])
            strokes = [element for element in node.iter() if element.get('stroke') is not None]
            self.assertEqual(len(strokes), 1)
            self.assertEqual(strokes[0].get('d'), badges.ICONS[channel])
            self.assertEqual(strokes[0].get('fill'), 'none')
            self.assertEqual(strokes[0].get('stroke'), 'var(--capink)')
            style = node.find('{*}style').text
            self.assertIn('prefers-color-scheme:dark', style)
            self.assertNotIn('stroke', style)
            self.assertEqual(len(node.findall('.//{*}linearGradient')), 2)
            self.assertIsNotNone(node.find('.//{*}feDropShadow'))

    def test_relief_surfaces_do_not_rely_on_the_shadow_filter(self):
        for channel, tag in [('stable', 'v1.2.' + '9' * 180), ('beta', 'v1.2.3-beta.' + '9' * 180)]:
            node = ElementTree.fromstring(badges.svg(channel, tag))
            # The actual version insert and icon plate must remain visible even
            # in SVG renderers that ignore the optional shadow effect.
            surfaces = [el for el in node if el.get('fill') == 'url(#insert)']
            self.assertEqual(len(surfaces), 2)
            self.assertTrue(all(el.get('filter') is None for el in surfaces))
            self.assertEqual({el.tag.rsplit('}', 1)[-1] for el in surfaces}, {'path', 'rect'})
            shadow = [el for el in node if el.get('filter') == 'url(#lift)']
            self.assertEqual(len(shadow), 1)
            self.assertEqual(len(shadow[0]), 2)

    def test_relief_gradient_endpoints_have_accessible_contrast(self):
        def luminance(color):
            values = [int(color[n:n + 2], 16) / 255 for n in (1, 3, 5)]
            rgb = [v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4 for v in values]
            return sum(value * coef for value, coef in zip(rgb, (.2126, .7152, .0722)))

        def ratio(a, b):
            low, high = sorted((luminance(a), luminance(b)))
            return (high + .05) / (low + .05)

        for channel, palettes in badges.PALETTES.items():
            for i, palette in enumerate(palettes):
                top, bottom, ink, captop, capbottom, capink, _ = palette
                for color, surface in [(ink, top), (ink, bottom),
                                       (capink, captop), (capink, capbottom)]:
                    self.assertGreaterEqual(ratio(color, surface), 4.5, (channel, i))

    def test_theme_badges_have_live_ci_and_exact_published_version_labels(self):
        from urllib.parse import urlparse, parse_qs
        tags = {'stable': 'v1.1.0', 'beta': 'v1.1.1-beta.27'}
        block = badges.readme_block('eugggeneee/journal', tags)
        root = ElementTree.fromstring('<root>' + block + '</root>')
        rows = root.findall('p')
        self.assertEqual([len(x.findall('a')) for x in rows], [4, 3])
        for anchor in root.findall('.//a'):
            pic = anchor.find('picture')
            self.assertIsNotNone(pic)
            sources = pic.findall('source')
            self.assertEqual(len(sources), 2)
            for source, mode in zip(sources, ('dark', 'light')):
                self.assertEqual(source.get('media'), f'(prefers-color-scheme: {mode})')
                url = urlparse(source.get('srcset'))
                self.assertEqual((url.scheme, url.netloc), ('https', 'img.shields.io'))
                query = parse_qs(url.query)
                self.assertEqual(query['labelColor'], [badges.BADGE_THEME[mode]['label']])
                self.assertEqual(query['style'], ['flat'])
                if 'workflow/status' in url.path:
                    self.assertEqual(query['branch'], ['main'])
                    self.assertEqual(query['event'], ['push'])
                    self.assertNotIn('color', query)  # real status is never overridden
                else:
                    self.assertIn('color', query)
        self.assertIn('/ci.yml/badge.svg?branch=main&amp;event=push', block)
        self.assertIn('beta-v1.1.1--beta.27-', block)
        self.assertIn('release-v1.1.0-', block)
        self.assertIn('/github/license/eugggeneee/journal', block)
        self.assertIn('/badge/Android-APK-', block)
        self.assertIn('/badge/iOS-IPA-', block)
        self.assertIn('/badge/Flutter-Dart-', block)

    def test_committed_fallback_cards_match_current_readme_links(self):
        block = (ROOT / 'README.md').read_text().split(badges.START, 1)[1].split(badges.END, 1)[0]
        root = ElementTree.fromstring('<root>' + block + '</root>')
        for channel in ('stable', 'beta'):
            matches = [anchor for anchor in root.findall('.//a')
                       if any(img.get('src') == f'assets/readme/{channel}.svg'
                              for img in anchor.findall('.//img'))]
            self.assertEqual(len(matches), 1)
            tag = matches[0].get('href').rsplit('/', 1)[1]
            self.assertEqual((ROOT / 'assets/readme' / f'{channel}.svg').read_text(),
                             badges.svg(channel, tag))

    def test_readme_uses_verified_high_density_native_derivatives_in_both_appearances(self):
        directory = ROOT / 'assets/readme'
        manifest = json.loads((directory / 'ios-icon-provenance.json').read_text())
        self.assertEqual(manifest['schema'], 'journal-readme-native-ios-icon-v2')
        self.assertEqual(manifest['artifactUploadConclusion'], 'success')
        self.assertGreater(manifest['artifact']['id'], 0)
        self.assertGreater(manifest['nativeReference']['artifactId'], 0)
        self.assertRegex(manifest['sourceCommit'], r'^[0-9a-f]{40}$')
        self.assertRegex(manifest['iconTree'], r'^[0-9a-f]{40}$')
        self.assertRegex(manifest['artifact']['sha256'], r'^[0-9a-f]{64}$')
        self.assertRegex(manifest['nativeReference']['zipSHA256'], r'^[0-9a-f]{64}$')
        self.assertEqual(manifest['derivation']['size'], 448)
        self.assertEqual(manifest['derivation']['displayWidth'], 112)
        self.assertEqual(manifest['derivation']['density'], 4)
        for filename in ('ios-icon.png', 'ios-icon-dark.png'):
            path = directory / filename
            info = manifest['images'][filename]
            self.assertEqual(hashlib.sha256(path.read_bytes()).hexdigest(), info['sha256'])
            self.assertEqual(path.stat().st_size, info['size'])
            self.assertLess(info['size'], 250_000)
            self.assertEqual(info['colorSpace'], 'sRGB')
            source = info['nativeSource']
            self.assertEqual((source['width'], source['height'], source['colorSpace']),
                             (1024, 1024, 'Display P3'))
            self.assertRegex(source['sha256'], r'^[0-9a-f]{64}$')
            self.assertGreater(source['size'], info['size'])
            with Image.open(path) as image:
                self.assertEqual((image.mode, image.size), ('RGBA', (448, 448)))
                self.assertEqual(image.info.get('srgb'), 1)
                alpha = image.getchannel('A')
                self.assertEqual(alpha.getpixel((0, 0)), 0)
                self.assertEqual(alpha.getpixel((224, 224)), 255)
        readme = (ROOT / 'README.md').read_text().split(badges.START, 1)[0]
        self.assertIn('<picture>', readme)
        self.assertIn('media="(prefers-color-scheme: dark)" srcset="assets/readme/ios-icon-dark.png"', readme)
        self.assertIn('src="assets/readme/ios-icon.png"', readme)
        self.assertIn('alt="Значок Journal для iOS"', readme)

    def test_badges_workflow_is_read_only_and_preserves_auditable_source(self):
        workflow = (ROOT / '.github/workflows/readme-badges.yml').read_text(encoding='utf-8')
        for expected in ('contents: read', 'persist-credentials: false',
                         'scripts/readme/release_badges.py', 'git diff --check',
                         'git rev-parse HEAD', 'name: verified-readme-badges',
                         'if-no-files-found: error', 'README.md', 'assets/readme/stable.svg',
                         'assets/readme/beta.svg', 'readme-source-sha'):
            self.assertIn(expected, workflow)
        for forbidden in ('contents: write', 'git commit', 'git push', 'git reset --hard'):
            self.assertNotIn(forbidden, workflow)


if __name__ == '__main__':
    unittest.main()
