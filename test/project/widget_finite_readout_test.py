"""Static regression contracts for failures measured by native Apple probes.

Actual region placement/meaning is checked by the separate Apple runtime
matrix. These tests protect the verified font metric and fallback order.
"""
import math
from pathlib import Path
import struct
import unittest

ROOT = Path(__file__).resolve().parents[2]
VIEW = (ROOT / "scripts/widgets/ios_v2/JournalWidgetView.swift").read_text()
BOARD = (ROOT / "scripts/widgets/ios_v2/JournalBoard.swift").read_text()


class WidgetFiniteReadoutTest(unittest.TestCase):
    def test_timer_font_vertical_metrics_match_actual_band_cap(self):
        font = (ROOT / "assets/fonts/JournalTimerDigits-Regular.ttf").read_bytes()
        count = struct.unpack_from(">H", font, 4)[0]
        tables = {}
        for i in range(count):
            tag, _, offset, _ = struct.unpack_from(">4sIII", font, 12 + 16 * i)
            tables[tag] = offset
        upem = struct.unpack_from(">H", font, tables[b"head"] + 18)[0]
        asc, desc, gap = struct.unpack_from(">hhh", font, tables[b"hhea"] + 4)
        em = (asc - desc + gap) / upem
        self.assertEqual(em, 1.448)
        # Exact failure bands observed on iPhone 18 Pro / iOS 27.
        for nominal, height in ((48.36, 52.0), (37.0, 32.48)):
            with self.subTest(height=height):
                small = max(22, nominal - 7)
                bounded = max(18, min(max(22, small - 4), math.floor((height - 2) / em)))
                self.assertGreaterEqual(bounded, 20)
                self.assertLessEqual(bounded * em + 2, height)

    def test_readout_fallback_uses_measured_height_and_whole_unit(self):
        readout = VIEW.split("private func fittedReadout(", 1)[1].split(
            "private func fittedHint(", 1
        )[0]
        self.assertIn("floor((height-2)/1.448)", readout)
        self.assertIn("intrinsicReadout(bounded,unitSize:11,stacked:false,centered:true)", readout)
        self.assertIn("intrinsicReadout(max(18,bounded-4),unitSize:11,stacked:false,centered:true)", readout)
        self.assertNotIn("unitSize:11,stacked:true", readout)
        self.assertEqual(VIEW.count("height:valueH)}}"), 2)
        self.assertIn("Text(card.unit).journalSystemFont(", VIEW)

    def test_medium_grade_hint_fits_entire_chip_without_discarding_copy(self):
        # Actual rejected native render 7eca02a / iPad on SDK 27.1:
        # 338pt widget, 30pt outside margin, 51% left column, 58% value
        # fraction, 6pt seam; the full 10pt SF label measured 52.5pt.
        width=(338-30)*.51
        side=width-width*.58-6
        self.assertAlmostEqual(side,59.9736)
        self.assertGreater(52.5+16,side)
        self.assertLessEqual(52.5+6,side)
        candidate=VIEW.split("private func hintCandidate(",1)[1].split("private func compactGradeHint(",1)[0]
        self.assertIn(".fixedSize()",candidate)
        self.assertIn(".padding(.horizontal,h).padding(.vertical,v)",candidate)
        hint=VIEW.split("private func fittedHint(",1)[1].split("private var shortHint",1)[0]
        self.assertIn("ViewThatFits(in:[.horizontal,.vertical])",hint)
        self.assertLess(hint.index("hintCandidate(value,size:10,weight:.semibold,h:3,v:2)"),
                        hint.index("hintCandidate(alternative,size:size,h:h,v:v)"))
        self.assertIn(".accessibilityLabel(value)",hint)
        self.assertNotIn(".clipped()",hint)
        self.assertNotIn(".minimumScaleFactor",hint)
        self.assertNotIn(".lineLimit(",hint)
        self.assertIn('["отметка","отметки","отметок"].contains(String(parts[1]))',VIEW)
        # Both Apple devices still render the actual failing grade card plus
        # the ordinary light and accessibility cases through the real probe.
        import sys
        sys.path.insert(0,str(ROOT/"scripts/acceptance"))
        from cases_v2 import manifest
        for device in ("iPhone","iPad"):
            medium=[c for c in manifest(device) if c["kind"]=="grades" and c["family"]=="medium"]
            self.assertTrue(any(c["id"]=="grades-medium-dark" for c in medium))
            self.assertTrue(any(c["theme"]=="light" for c in medium))
            self.assertTrue(any(c["textScale"]=="maximum" for c in medium))

    def test_real_row_text_precedes_generic_fallback(self):
        text = VIEW.split("private func fittedText(", 1)[1].split("private var phaseTitle", 1)[0]
        self.assertLess(
            text.index("Text(value).journalSystemFont(small,style,weight).dynamicTypeSize(.large)"),
            text.index("Text(alternative).journalSystemFont("),
        )
        self.assertIn("accessibilityLabel(value)", text)
        row = VIEW.split("private func shortDetail(", 1)[1].split("private func fittedDigits(", 1)[0]
        self.assertIn("lastAlternative:safeRowFallback(r.detail)", row)
        self.assertIn('value == "За семестр" ? "Семестр":value', row)
        self.assertNotIn('return "В Journal"', row)

    def test_tomorrow_is_named_before_confirmed_rest_or_unpublished_return(self):
        start = BOARD.index("m.refreshID=target;")
        label = BOARD.index('if target == tomorrow {m.eyebrow="Завтра · "+shortDate(target)}', start)
        status_guard = BOARD.index("guard let d, d.status == .scheduled", start)
        self.assertLess(label, status_guard)
        self.assertIn("if target != tomorrow {m.eyebrow = dateLabel", BOARD[status_guard:])
        self.assertIn('if isCached{return "Завтра · кэш"}', VIEW)

    def test_zero_absence_summary_preserves_full_semester_label(self):
        # Actual SDK 27.1 Medium row interior after padding and seam.
        width = 126.92
        left = min(max(62, width * .32), min(88, width - 5))
        right = width - left - 5
        self.assertGreaterEqual(left, 56.5)
        self.assertGreater(right, 55)
        self.assertIn('entry.kind == .absences && r.label == "За семестр" ? 62:', VIEW)
        self.assertIn('entry.kind == .now || entry.kind == .schedule ? 44:42', VIEW)

    def test_unpublished_week_uses_complete_meaning_at_narrow_detail_width(self):
        # Three genuine rows were clipped at 67.92pt; the original phrase
        # remains the VO value, and the alternative has two whole words.
        self.assertIn('value == "Не опубликовано" ? "Нет\\nпубликации":shortState(value)', VIEW)
        self.assertEqual(VIEW.count("entry.kind == .week {return weekRowCopy(value)}"), 2)
        self.assertIn('accessibilityLabel(value)', VIEW)
        self.assertIn('entry.kind == .week ? 54:', VIEW)

    def test_compact_phase_and_status_are_not_replaced_by_app_name(self):
        self.assertIn('case "До первой пары":return "До пары"', VIEW)
        self.assertIn('case "Пары закончились":return "День завершён"', VIEW)
        self.assertIn("return shortState(card.hintTitle ?? card.title)", VIEW)
        hint = VIEW.split("private var shortHint:", 1)[1].split("private var showsRail:", 1)[0]
        self.assertNotIn('return "В Journal"', hint)


if __name__ == "__main__":
    unittest.main()
