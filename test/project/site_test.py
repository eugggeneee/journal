import json
from pathlib import Path
import sys
import unittest
from urllib.parse import unquote

sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'scripts/site'))
from install import install, obtainium_url
from material import releases


class Labels:
    def t(self,*labels):
        return labels[2]

    def link(self,route,text,cls=''):
        return f'<a href="{route}">{text}</a>'


def release(tag, prerelease=False, draft=False):
    return {'tag_name':tag,'draft':draft,'prerelease':prerelease,'body':'### Что нового\n\n- News\n\n### Files\nOther',
            'assets':[],'published_at':'2026-12-01T00:00:00Z'}


class SiteTest(unittest.TestCase):
    def test_channels_and_notes(self):
        data = releases([[release('v1.3.0',draft=True),release('v1.2.0-beta.4',True),release('v1.2.0')],
                         [release('v1.2.0-rc.1',True),release('v1.2.0-beta.11',True),release('v1.2.0-beta.99')]])
        self.assertEqual([r['tag'] for r in data],['v1.2.0','v1.2.0-rc.1','v1.2.0-beta.11','v1.2.0-beta.4'])
        self.assertEqual(data[0]['notes'],'- News')

    def test_missing_assets_and_late_beta(self):
        stable, beta = releases([[release('v1.0.3'),release('v1.0.2-beta.4',True)]])
        latest = {'stable':stable,'beta':beta}
        html = install(Labels(),'ios',beta,latest,None)
        self.assertIn('File currently unavailable',html)
        self.assertIn('newer than this beta',html)
        self.assertNotIn('altstore-classic://',html)

    def test_rc_has_no_store_subscription(self):
        item = releases([[release('v1.0.2-rc.1',True)]])[0]
        html = install(Labels(),'android',item,{},None)
        self.assertIn('manually',html)
        self.assertNotIn('obtainium://',html)

    def test_obtainium_beta_selects_only_beta(self):
        import re
        settings = json.loads(json.loads(unquote(obtainium_url(True).split('/app/')[1]))['additionalSettings'])
        self.assertTrue(settings['includePrereleases'])
        pattern = settings['filterReleaseTitlesByRegEx']
        self.assertIsNotNone(re.search(pattern,'Journal v1.0.2-beta.4'))
        self.assertIsNone(re.search(pattern,'Journal v1.0.2-rc.1'))
        self.assertIsNone(re.search(pattern,'Journal v1.0.2'))
