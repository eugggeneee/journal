"""Beta27 Home parity capture: real fixture states, no historical scene drift."""
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/screenshots'))
import app_states

HOME_IDS = {'home-loading', 'home-waiting', 'home-no-group', 'home-saturday-rest',
            'home-offline', 'home-error', 'home-archive', 'home-rest',
            'home-possible-rest', 'home-deadline-rest'}
EXTRA = HOME_IDS | {s+'-folded' for s in HOME_IDS} | {
    'home-oled-soft', 'home-oled-expressive', 'schedule-oled-soft', 'schedule-oled-expressive'}


class HomeHeroScenes(unittest.TestCase):
    def test_exact_gating_historical_and_candidate_contract(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory)
            shutil.copytree(ROOT / 'lib', app / 'lib')
            (app / 'pubspec.yaml').write_text('version: 1.1.1-beta.26+102\n')
            old = set(app_states.extra_scenes(app))
            self.assertFalse(old & EXTRA)
            (app / 'pubspec.yaml').write_text('version: 1.1.1-beta.27+103\n')
            new = set(app_states.extra_scenes(app))
            self.assertEqual(new - old, EXTRA | app_states.EXTENSION_SCENES | app_states.ARTWORK_SCENES)
            self.assertLess(old, new)
            (app / 'lib/ui/home/hero_emblem.dart').unlink()
            with self.assertRaisesRegex(ValueError, 'missing source'):
                app_states.extra_scenes(app)

    def test_requires_real_journal_and_fold_interaction(self):
        part = app_states._parts()['homehero']
        for anchor in ('JournalApp(store: store, repo: heroRepo)',
                       'HomeHeroEmblem', "w.tooltip == 'Свернуть карточку'", 'await tester.tap(fold)',
                       'store.setTransparencyTopBars(true)', 'store.setTransparencyBottomNav(true)'):
            self.assertIn(anchor, part)
        self.assertNotIn('RenderRepaintBoundary', part)
        self.assertNotIn('toImageSync', part)
        self.assertIn('pending?.complete', part)
        self.assertIn('store.settings.group = savedHeroGroup', part)


if __name__ == '__main__':
    unittest.main()
