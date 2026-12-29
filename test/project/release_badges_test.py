import importlib.util
import tempfile
import unittest
from pathlib import Path
from xml.etree import ElementTree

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
                    self.assertEqual(node.attrib['height'], '34')
                    self.assertEqual(node.findall('{*}text')[-1].text, tag[1:])

    def test_refresh_keeps_only_the_two_release_badges(self):
        tags = {'stable': 'v1.0.3', 'beta': 'v1.0.4-beta.18'}
        official = badges.readme_block('eugggeneee/journal', tags)
        self.assertEqual(official.count('<a href='), 2)
        self.assertEqual(official.count('<img src='), 2)
        self.assertIn('/releases/tag/v1.0.3', official)
        self.assertIn('/releases/tag/v1.0.4-beta.18', official)
        self.assertIn('src="assets/readme/stable.svg"', official)
        self.assertIn('src="assets/readme/beta.svg"', official)
        self.assertNotIn('  <br>', official)
        self.assertEqual({p.name for p in (ROOT / 'assets/readme').iterdir()}, {'stable.svg', 'beta.svg'})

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
            self.assertEqual(block.count('<a href='), 2)

    def test_compact_threshold_and_unbounded_numeric_order(self):
        for channel in ('stable', 'beta'):
            prefix = 'v1.0.' if channel == 'stable' else 'v1.0.4-beta.'
            max_glyphs = (badges.MAX_BADGE_WIDTH - badges.compact_width(channel, '')) // badges.GLYPH_ADVANCE
            tag = prefix + '9' * (max_glyphs - len(prefix) + 1)
            compact = ElementTree.fromstring(badges.svg(channel, tag))
            wrapped = ElementTree.fromstring(badges.svg(channel, tag + '0'))
            self.assertEqual(compact.get('height'), '34')
            self.assertGreater(int(wrapped.get('height')), 34)
        a = 'v1.0.4-beta.' + '9' * 4500
        b = 'v1.0.4-beta.1' + '0' * 4500
        self.assertEqual(badges.beta_tag([release(b), release(a)]), b)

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
