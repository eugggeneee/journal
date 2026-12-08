import json
from pathlib import Path
import sys
import unittest
from urllib.parse import unquote

sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'scripts/site'))
from help_pages import help_page
from install import obtainium_url, panel
from layout import Page, human_date
from material import releases
from shapes import POINTS, SHAPES, radii, shape_svg, shapes_json
from layout import NAV, Page, ld, used_shapes


def release(tag, prerelease=False, draft=False):
    return {'tag_name':tag,'draft':draft,'prerelease':prerelease,'body':'### Что нового\n\n- News\n\n### Files\nOther',
            'assets':[],'published_at':'2026-12-01T00:00:00Z'}


class SiteTest(unittest.TestCase):
    def test_release_date_in_russian(self):
        self.assertEqual(human_date('2026-12-01'), '1 декабря 2026')
        self.assertEqual(human_date('2027-01-09'), '9 января 2027')

    def test_help_with_gallery_renders_both_themes(self):
        class Gallery:
            def has(self, path):
                return True

            def shot(self, scene, mode):
                return f'https://example.invalid/{mode}/{scene}.webp'

        html = help_page(Page({'key': 'test-key'}, [], ''), Gallery(), 'test-key')
        self.assertIn('data-l="https://example.invalid/light/', html)
        self.assertIn('data-d="https://example.invalid/dark/', html)

    def test_channels_and_notes(self):
        data = releases([[release('v1.3.0',draft=True),release('v1.2.0-beta.4',True),release('v1.2.0')],
                         [release('v1.2.0-rc.1',True),release('v1.2.0-beta.11',True),release('v1.2.0-beta.99')]])
        self.assertEqual([r['tag'] for r in data],['v1.2.0','v1.2.0-rc.1','v1.2.0-beta.11','v1.2.0-beta.4'])
        self.assertEqual(data[0]['notes'],'- News')

    def test_missing_assets_and_late_beta(self):
        stable, beta = releases([[release('v1.0.3'),release('v1.0.2-beta.4',True)]])
        latest = {'stable':stable,'beta':beta}
        html = panel('ios',beta,latest)
        self.assertIn('Файл пока недоступен',html)
        self.assertIn('новее этой беты',html)
        self.assertNotIn('altstore-classic://',html)

    def test_rc_has_no_store_subscription(self):
        item = releases([[release('v1.0.2-rc.1',True)]])[0]
        html = panel('android',item,{})
        self.assertIn('вручную',html)
        self.assertNotIn('obtainium://',html)

    def test_obtainium_beta_selects_only_beta(self):
        import re
        settings = json.loads(json.loads(unquote(obtainium_url(True).split('/app/')[1]))['additionalSettings'])
        self.assertTrue(settings['includePrereleases'])
        pattern = settings['filterReleaseTitlesByRegEx']
        self.assertIsNotNone(re.search(pattern,'Journal v1.0.2-beta.4'))
        self.assertIsNone(re.search(pattern,'Journal v1.0.2-rc.1'))
        self.assertIsNone(re.search(pattern,'Journal v1.0.2'))


class ExpressiveSiteTest(unittest.TestCase):
    def test_shapes_share_one_grid_and_fit_viewbox(self):
        for name in SHAPES:
            values = radii(name)
            self.assertEqual(len(values), POINTS)
            self.assertLessEqual(max(values), 1)
            self.assertGreater(min(values), .5)
        self.assertEqual(set(json.loads(shapes_json())), set(SHAPES))

    def test_static_shape_markup_and_usage(self):
        svg = shape_svg('cookie', 'shape', 'cookie,sunny')
        self.assertIn('data-morph="cookie,sunny"', svg)
        self.assertEqual(used_shapes(svg), ['cookie', 'sunny'])

    def test_menu_has_four_sections_and_no_screens_page(self):
        self.assertEqual([route for route, _, _ in NAV], ['', 'install/', 'releases/', 'help/'])
        self.assertFalse((Path(__file__).resolve().parents[2] / 'scripts/site/screens.py').exists())

    def test_structured_data_is_escaped_json(self):
        block = ld({'name': '</script><b>'})
        self.assertNotIn('</script><b>', block)
        self.assertEqual(block.count('</script>'), 1)

    def test_structured_data_describes_app_on_home_and_crumbs_elsewhere(self):
        assets = {'logo': '/journal/assets/logo.png'}
        page = Page(assets, [])
        page.app = {'version': 'v1.0.3', 'date': '2026-12-04'}
        home = page.structured('', 'Journal')
        self.assertIn('MobileApplication', home)
        self.assertIn('"softwareVersion":"1.0.3"', home)
        self.assertIn('BreadcrumbList', page.structured('help/', 'Помощь'))
