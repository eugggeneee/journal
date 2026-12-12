import sys
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[2] / 'scripts/widgets'
sys.path.insert(0, str(SCRIPTS))
from springboard_probe import empty_home_point, is_springboard, timer_present, unique_alias


class NativeSpringBoardProbeTest(unittest.TestCase):
    def entry(self, alias, label, role='Button', frame=None):
        return dict(aliases={'at':int(str(alias).lstrip('@'))}, label=label, role=role, frame=frame)

    def home(self, *rows):
        return {'appPackage':'com.apple.springboard', 'screen':{'x':0, 'y':0, 'w':402,'h':874},
                'entries': list(rows)}

    def test_selects_only_unique_visible_alias_with_right_role(self):
        rows = [self.entry('@4', 'Journal', 'StaticText'), self.entry(12, 'Journal', 'Button')]
        self.assertEqual(unique_alias(self.home(*rows), ('Journal',), ('Button', 'ListItem')), '@12')
        self.assertIsNone(unique_alias(self.home(*rows, self.entry('@13','Journal')), ('Journal',)))
        self.assertIsNone(unique_alias(self.home(self.entry('@0','Journal')), ('Journal',)))

    def test_no_capture_for_mock_gallery_or_editor(self):
        rows = [self.entry(1,'До звонка','StaticText'), self.entry(2,'До конца пары','StaticText')]
        self.assertTrue(timer_present(self.home(*rows)))
        self.assertFalse(timer_present(self.home(*rows, self.entry(3,'Add Widget'))))
        self.assertFalse(timer_present(self.home(*rows, self.entry(3,'Готово'))))
        self.assertFalse(timer_present({'appPackage':'eugggeneee.journal','entries':rows}))
        self.assertFalse(is_springboard({'appPackage':'eugggeneee.journal','appLabel':'SpringBoard'}))

    def test_selects_unoccupied_point_only_with_matching_geometry(self):
        occupied = self.entry(1,'Journal', frame={'origin':{'x':180,'y':640},'size':{'width':60,'height':70}})
        point = empty_home_point(self.home(occupied))
        self.assertIsNotNone(point)
        x,y = point
        self.assertFalse(174 <= x <= 246 and 634 <= y <= 716)
        self.assertIsNone(empty_home_point(self.home()))
        bad = self.home(occupied)
        bad['screen']={'x':0,'y':0,'w':874,'h':402}
        self.assertIsNone(empty_home_point(bad))
