"""Release-specific folded clock selector checks; no synthetic native proof."""
import hashlib
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/screenshots'))
import app_states

class StableFoldedClockTest(unittest.TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory();self.addCleanup(temp.cleanup)
        self.app=Path(temp.name)
        self.day_card=self.app/'lib/ui/home/day_card.dart'
        self.day_card.parent.mkdir(parents=True)
        self.day_card.write_text(app_states.LEGACY_FOLDED_CLOCK_ANCHOR)
        self.fixture_sha=hashlib.sha256(self.day_card.read_bytes()).hexdigest()
        self.recipe=app_states._parts()['clock']

    def rewrite(self,revision=app_states.STABLE_FOLDED_CLOCK_SOURCE):
        with patch.object(app_states,'STABLE_FOLDED_CLOCK_SHA256',self.fixture_sha), \
             patch.object(app_states.subprocess,'check_output',return_value=revision+'\n'):
            return app_states.folded_clock_compatibility(self.app,self.recipe)

    def test_exact_stable_contract_checks_visual_and_accessible_clock(self):
        new=self.rewrite()
        self.assertIn("find.text('1:01 мин до начала')",new)
        self.assertIn("1 час 1 минута до начала в 12:11",new)
        self.assertIn('w.excludeSemantics',new)
        self.assertIn('expect(store.settings.dayCardFolded, isTrue)',new)
        self.assertIn("expect(find.byKey(const ValueKey('home-timer-clock')), findsNothing)",new)
        self.assertIn("await checkShot('home-countdown-folded-61', foldedClock);",new)
        self.assertNotIn(app_states.MODERN_FOLDED_SHOT,new)
        self.assertEqual(self.recipe,new.replace(app_states.STABLE_FOLDED_SHOT,app_states.MODERN_FOLDED_SHOT))
        self.assertEqual(app_states.STABLE_FOLDED_CLOCK_SOURCE,'007c3efcec2b79f11f93aa5964d01253cf65dcfd')
        self.assertEqual(app_states.STABLE_FOLDED_CLOCK_SHA256,'e4195084ba1da5dd0dbfcda6ee9a9ba537b34d8e0a4cebd6310d0c9e111215ba')

    def test_wrong_source_and_changed_bytes_fail_closed(self):
        with self.assertRaisesRegex(ValueError,'Unreviewed legacy'):
            self.rewrite('a'*40)
        self.day_card.write_text(app_states.LEGACY_FOLDED_CLOCK_ANCHOR+' changed')
        with self.assertRaisesRegex(ValueError,'Unreviewed legacy'):
            self.rewrite()

    def test_wrong_scene_recipe_not_silently_accepted(self):
        for recipe in ('',self.recipe+self.recipe):
            with patch.object(app_states,'STABLE_FOLDED_CLOCK_SHA256',self.fixture_sha), \
                 patch.object(app_states.subprocess,'check_output',return_value=app_states.STABLE_FOLDED_CLOCK_SOURCE+'\n'):
                with self.assertRaisesRegex(ValueError,'Unexpected folded countdown'):
                    app_states.folded_clock_compatibility(self.app,recipe)

    def test_current_source_and_scene_set_unchanged(self):
        with patch.object(app_states.subprocess,'check_output') as git:
            self.assertEqual(app_states.folded_clock_compatibility(ROOT,self.recipe),self.recipe)
            git.assert_not_called()
        self.assertIn("find.text('1:01 ч:мин до начала')",self.recipe)
