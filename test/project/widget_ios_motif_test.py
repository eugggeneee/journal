"""Stable native widget background selection, finite square/lesson rows."""
from pathlib import Path
import hashlib
import json
import re
import unittest

ROOT=Path(__file__).resolve().parents[2]
W=ROOT/'scripts/widgets'
VIEW=(W/'ios_v2/JournalWidgetView.swift').read_text()
BOARD=(W/'ios_v2/JournalBoard.swift').read_text()
NATIVE=(W/'ios_v2/JournalWidgetMotif.swift').read_text()
PROBE=(ROOT/'scripts/acceptance/Probe.swift').read_text()
CHOICES=list(map(lambda i:f'{i:02d}',range(1,11)))+['solid']
ENUM=['original','orbit','petals','tide','fold','ribbons','bloom','cloud','slice','echo','solid']
DATA=json.loads((W/'widget_motifs.json').read_text())


class IOSWidgetMotifTest(unittest.TestCase):
    def test_exact_shared_vectors_and_stable_original(self):
        self.assertEqual(list(DATA['layers']),CHOICES)
        self.assertEqual(DATA['default'],'01')
        self.assertEqual(DATA['names']['01'],'Классический')
        self.assertEqual(DATA['names']['solid'],'Сплошной фон')
        self.assertEqual(DATA['layers']['solid'],[])
        # These are the original two Penpot vector layers, not a resampled
        # approximation. New motifs use the same normalized coordinate frame.
        original=json.dumps(DATA['layers']['01'],separators=(',',':'),sort_keys=True)
        self.assertEqual(hashlib.sha256(original.encode()).hexdigest(),
                         '6196171db372f7fb3ab82c7423357aef251a3ee047ab06928dd2c2ff70dc84c9')
        for choice,name in zip(CHOICES,ENUM):
            block=NATIVE.split(f'case .{name}:return [',1)[1]
            block=block.split('case .',1)[0].split('static func path',1)[0]
            actual=[]
            for alpha,stroke,points in re.findall(
                    r'Layer\(alpha:([\d.]+),stroke:([\d.]+),points:\[(.*?)\]\)',block,re.S):
                coordinates=[float(n) for n in re.findall(r'-?\d+\.\d+',points)]
                self.assertEqual(len(coordinates)%2,0)
                actual.append(dict(alpha=float(alpha),stroke=float(stroke),points=coordinates))
            self.assertEqual(actual, DATA['layers'][choice],choice)
            self.assertLessEqual(sum(len(x['points'])//2 for x in actual),259)
        self.assertIn('if layer.stroke==0 { p.closeSubpath() }',NATIVE)
        self.assertIn('lineWidth:s*layer.stroke,lineCap:.round,lineJoin:.round',NATIVE)

    def test_configuration_migrates_without_duplicate_selector(self):
        self.assertIn('choice ?? (legacy ? .original:.solid)',BOARD)
        self.assertIn('var motif = JournalMotif.original',BOARD)
        self.assertNotIn('var illustrations =',BOARD)
        self.assertIn('now.illustrations=false',PROBE)
        self.assertIn('now.motif=nil',PROBE)
        self.assertIn('other.options.motif == .original',PROBE)
        self.assertIn('for choice in JournalMotif.allCases',PROBE)

    def test_protected_contexts_and_square_widgets_never_paint_motif_or_rail(self):
        self.assertIn('!safe && !mono && showsBackground ? entry.options.motif:.solid',VIEW)
        self.assertIn('if renderedMotif != .solid',VIEW)
        self.assertIn('JournalWidgetMotif.draw(renderedMotif',VIEW)
        self.assertIn('JournalRegionAudit.shared.inspect("motif-"+motif.rawValue',NATIVE)
        self.assertIn('motifRoles != expectedRole',PROBE)
        self.assertIn('private var showsRail:Bool {!compact',VIEW)
        small=VIEW.split('private func smallFace',1)[1].split('private func actionTiles',1)[0]
        self.assertNotIn('region("rail"',small)
        self.assertIn('compact ? 6:8',VIEW)
        self.assertIn('compact && small>10',VIEW)

    def test_four_rows_only_if_finite_measured_space(self):
        self.assertIn('scheduleRows ? 4:7',VIEW)
        self.assertIn('scheduleRows ? 4:(showsRefresh ? 2:3)',VIEW)
        self.assertIn('Int((height+4)/(minRow+4))',VIEW)
        self.assertIn('card.rows.count>=4 ? 60:70',VIEW)
        # Native matrix dimensions after the fixed 15pt margin. The wide
        # iPad now has four >=33pt rows without squeezing the header/rail.
        for h,wide in ((354-30,False),(338-30,True),(550-30,False)):
            head=min(52,h*.17);metric=min(60 if wide else 70,h*.23)
            remaining=h-head-metric-33-15
            self.assertGreaterEqual((remaining-3*4)/4,33)
        self.assertIn('actualLessonRows>4',PROBE)
        self.assertIn('c.expectedLessonRows.map',PROBE)
        self.assertIn('c.expectedRail.map',PROBE)

if __name__=='__main__':unittest.main()
