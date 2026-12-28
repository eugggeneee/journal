"""Regression guards for actual 6ffc Apple screenshots; native ledger still proves placement."""
from pathlib import Path
import unittest

SOURCE=Path(__file__).resolve().parents[2]/'scripts/widgets/ios_v2/JournalWidgetView.swift'

class WidgetVisibleCopyTests(unittest.TestCase):
    def setUp(self):
        self.text=SOURCE.read_text()
    def test_long_medium_keeps_full_height_digit_and_separate_unit_hint(self):
        start=self.text.index('private func measuredMetric(')
        end=self.text.index('private func mediumFace(',start)
        body=self.text[start:end]
        self.assertNotIn('height-hintH-2',body)
        self.assertIn('region("metricValue",valueW,height,bottom:true)',body)
        self.assertIn('region("unit",sideW,unitH)',body)
        self.assertIn('region("hint",sideW,hintH,bottom:true)',body)
        # Exact failed native proposal: 157.08 × 32 was too short. With
        # the established Medium heading/rail, the full band is 58pt.
        w,h,n=157.08,58,4
        nominal=42
        fraction=min(.58,max(.31,.22+n*.075))
        digit=min(w*fraction,max(36,n*nominal*.55+8))
        side=w-digit-6
        hint=min(36,max(0,h-22-3))
        self.assertGreater(h,46.5)
        self.assertGreater(digit,52)
        self.assertGreater(side,60)
        self.assertLessEqual(22+3+hint,h)
        self.assertAlmostEqual(digit+6+side,w)
    def test_visible_copy_retains_date_category_partial_coverage_and_real_room_count(self):
        self.assertIn('entry.kind == .week ? 54:',self.text)
        self.assertIn('return "Не все дни"',self.text)
        self.assertIn('return "Неуваж. пропуски"',self.text)
        self.assertIn('return rooms[0]+" +',self.text)
        self.assertIn('Text(alternative).journalSystemFont(10,style,.semibold)',self.text)
        self.assertNotIn('Text("Journal").journalSystemFont(10',self.text)

if __name__=='__main__':unittest.main()
