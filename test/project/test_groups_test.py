import unittest
from scripts.project.test_groups import groups
from pathlib import Path


ROOT=Path(__file__).resolve().parents[2]

class DiscoveryTest(unittest.TestCase):
    def test_all_files_once_even_without_timings(self):
        files = list("abcdefgh")
        a,b = groups(files,{"a":700,"b":500,"old":900})
        self.assertCountEqual(a+b,files)
        self.assertFalse(set(a)&set(b))
        self.assertNotIn('b',a)
        self.assertEqual([a,b],groups(files[::-1],{"a":700,"b":500,"old":900}))
        with self.assertRaises(ValueError):
            groups([], {})

    def test_artwork_regression_baseline_and_independent_variant_gate(self):
        grouped=(ROOT/'scripts/project/test_groups.py').read_text()
        ci=(ROOT/'.github/workflows/ci.yml').read_text()
        define='--dart-define=JOURNAL_ARTWORK_VARIANT=0'
        self.assertIn(define,grouped)
        self.assertIn(define,ci)
        variants=ci.split('JOURNAL_ARTWORK_HOME_MATRIX: \'1\'',1)[1]
        self.assertNotIn(define,variants)
        for name in ('home_state_contract_test.dart','current_schedule_room_pill_test.dart','artwork_patterns_test.dart'):
            self.assertIn('test/ui/'+name,variants)
        self.assertNotIn('JOURNAL_ARTWORK_VARIANT', (ROOT/'.github/workflows/release.yml').read_text())
