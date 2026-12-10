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
                (p / 'docs/readme').mkdir(parents=True)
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
                    node = ElementTree.parse(p / f'docs/readme/{channel}.svg').getroot()
                    self.assertEqual(node.attrib['height'], '34')
                    self.assertEqual(node.findall('{*}text')[-1].text, tag[1:])


if __name__ == '__main__':
    unittest.main()
