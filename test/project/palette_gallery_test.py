import importlib.util
import json
import os
import plistlib
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SCRIPTS = ROOT / 'scripts/screenshots'
sys.path.insert(0, str(SCRIPTS))
from palette_capture import fixture
from palette_publish import plan


class PaletteGalleryTest(unittest.TestCase):
    def test_exact_capture_recipe_parameterized_in_one_binary(self):
        with tempfile.TemporaryDirectory() as work:
            app = Path(work)
            test = app / 'integration_test/journal_screens_test.dart'
            test.parent.mkdir()
            test.write_text((SCRIPTS / 'scenes.dart.in').read_text(encoding='utf-8'), encoding='utf-8')
            info = app / 'ios/Runner/Info.plist'
            info.parent.mkdir(parents=True)
            with info.open('wb') as file:
                plistlib.dump({}, file)
            fixture(app, ['default','pink'], landscape=True)
            text = test.read_text(encoding='utf-8')
            self.assertEqual(text.count('void main()'), 1)
            self.assertNotIn('for (final theme in AppPalette.choices)', text)
            self.assertIn("'/palette/$palette/$name'", text)
            self.assertIn('..themeColor = palette', text)
            self.assertIn('const Duration(seconds: 150)', text)
            self.assertIn('const Timeout(Duration(minutes: 45))', text)
            self.assertLess(text.index('registerPortrait("pink")'), text.index('registerLandscape("default")'))
            landscape = (test.parent / 'journal_palette_landscape_test.dart').read_text()
            self.assertIn("'/palette/$palette/landscape/$mode/$name'", landscape)
            self.assertIn('store.setThemeColor(palette)', landscape)

    def test_twenty_palettes_sharded_without_duplication(self):
        ids = json.loads((ROOT / 'assets/icons/icons.json').read_text())
        env = {'REQUESTED_TAG':'v1.1.1-beta.3', 'SOURCE_SHA':'1'*40, 'LANDSCAPE':'true'}
        remote = {'tag_name':env['REQUESTED_TAG'], 'draft':False, 'prerelease':True,
                  'assets':[], 'immutable':False}
        with patch.dict(os.environ,env):
            result = plan(remote, ids)
            self.assertEqual(result['ready'], 'false')
            groups = json.loads(result['matrix'])['include']
            self.assertEqual([x for row in groups for x in row['palettes'].split(',')], ids)
            self.assertTrue(all(len(row['palettes'].split(',')) <= 4 for row in groups))
            self.assertEqual(len(groups), 5)
            self.assertEqual(sum(row['frames'] for row in groups), 1)
            remote['immutable'] = True
            with self.assertRaises(ValueError):
                plan(remote, ids)

    def test_recovery_only_recaptures_missing_final_shard_of_exact_stable(self):
        ids = json.loads((ROOT / 'assets/icons/icons.json').read_text())
        env = {'REQUESTED_TAG':'v1.1.0', 'SOURCE_SHA':'007c3efcec2b79f11f93aa5964d01253cf65dcfd',
               'LANDSCAPE':'false', 'RECOVER_STABLE':'true'}
        remote = {'tag_name':env['REQUESTED_TAG'], 'draft':False, 'prerelease':False,
                  'assets':[], 'immutable':False}
        with patch.dict(os.environ,env):
            result = plan(remote, ids)
            self.assertEqual(json.loads(result['matrix'])['include'],
                [{'shard':4, 'palettes':'orange,deepOrange,brown,blueGrey','frames':False}])
            self.assertEqual(result['has_archives'], 'true')
            with patch.dict(os.environ, {'SOURCE_SHA':'1'*40}), self.assertRaises(ValueError):
                plan(remote, ids)
            with self.assertRaises(ValueError):
                plan(remote, ids[::-1])

    @unittest.skipUnless(importlib.util.find_spec('PIL'), 'Optional Pillow')
    def test_physical_finishes_change_metal_not_display(self):
        from landscape import ipad_layers
        from palette_archive import finish_for
        from pack import names
        ids = json.loads((ROOT / 'assets/icons/icons.json').read_text())
        self.assertEqual(len(set(names(ids)) - {f'home-{key}' for key in ids if key != 'default'}), 46)
        self.assertEqual(finish_for('iphone','purple','dark'), 'lavender')
        self.assertEqual(finish_for('ipad','red','light'), 'pink')
        self.assertEqual(finish_for('ipad','default','dark'), 'silver')
        self.assertEqual(finish_for('ipad','amber','dark'), 'yellow')
        silver, mask, (left,top) = ipad_layers('light')
        for finish in ('dark','pink','yellow'):
            alt, opening, origin = ipad_layers(finish)
            self.assertEqual(origin, (left,top))
            self.assertEqual(opening.tobytes(),mask.tobytes())
            self.assertEqual(alt.getchannel('A').tobytes(),silver.getchannel('A').tobytes())
            self.assertEqual(alt.getpixel((alt.width//2,top-2)),silver.getpixel((alt.width//2,top-2)))
            self.assertNotEqual(alt.getpixel((alt.width//2,29)),silver.getpixel((alt.width//2,29)))
