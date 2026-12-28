"""Both native implementations must render the exact shared vector motif family."""
import json
import re
from pathlib import Path
import tempfile
import unittest
import sys
import xml.etree.ElementTree as ET
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
FLOAT=r'-?\d+\.\d+'
A='{http://schemas.android.com/apk/res/android}'
class WidgetArtTest(unittest.TestCase):
    def test_exact_native_vector_coordinates_and_opacity(self):
        plan=json.loads((ROOT/'scripts/widgets/widget_motifs.json').read_text())
        self.assertEqual(plan['default'],'01')
        ids=[f'{i:02}' for i in range(1,11)]+['solid']
        self.assertEqual(list(plan['layers']),ids)
        swift=(ROOT/'scripts/widgets/ios_v2/JournalWidgetMotif.swift').read_text()
        board=(ROOT/'scripts/widgets/ios_v2/JournalBoard.swift').read_text()
        native_ids=dict(re.findall(r'(\w+)="(\d{2}|solid)"',board.split('enum JournalMotif:',1)[1].split('}',1)[0]))
        self.assertEqual(set(native_ids.values()),set(ids))
        swift_parts=re.split(r'(?m)^\s{8}case \.(\w+):return ',swift)
        sw={}
        for name,part in zip(swift_parts[1::2],swift_parts[2::2]):
            layers=re.findall(r'Layer\(alpha:('+FLOAT+r'),stroke:('+FLOAT+r'),points:\[(.*?)\]\)',part,re.S)
            sw[native_ids[name]]=[{'alpha':float(a),'stroke':float(s),'points':[float(v) for v in re.findall(FLOAT,xy)]} for a,s,xy in layers]
        kotlin=(ROOT/'scripts/widgets/android_v2/JournalWidgetMotif.kt').read_text()
        kt_parts=re.split(r'(?m)^\s{8}"(\d{2})" to listOf\(',kotlin)
        kt={}
        for token,part in zip(kt_parts[1::2],kt_parts[2::2]):
            layers=re.findall(r'Layer\(('+FLOAT+r')f,\s*('+FLOAT+r')f,\s*floatArrayOf\((.*?)\)\)',part,re.S)
            kt[token]=[{'alpha':float(a),'stroke':float(s),'points':[float(v) for v in re.findall('('+FLOAT+r')f',xy)]} for a,s,xy in layers]
        self.assertIn('if (token=="solid") return',kotlin)
        kt['solid']=[]
        self.assertEqual(sw,plan['layers'])
        self.assertEqual(kt,plan['layers'])
        self.assertEqual([len(x['points']) for x in plan['layers']['01']],[96,96])
        self.assertEqual([x['alpha'] for x in plan['layers']['01']],[.08,.05])
        self.assertEqual(len({json.dumps(x,sort_keys=True) for x in plan['layers'].values()}),11)
        store=(ROOT/'scripts/widgets/android_v2/native/JournalWidgetStoreV2.java').read_text()
        labels=re.search(r'MOTIF_LABELS=\{([^}]+)\}',store)
        self.assertEqual(re.findall(r'"([^"]+)"',labels.group(1)),[plan['names'][key] for key in ids])
        self.assertFalse((ROOT/'assets/widgets/countdown.json').exists())
        self.assertFalse((ROOT/'scripts/widgets/art.py').exists())
        self.assertNotIn('assets/widgets/countdown.json',(ROOT/'pubspec.yaml').read_text())

    def test_square_schedule_uses_real_native_rows_without_progress_or_counter(self):
        with patch.object(sys,'path',[str(ROOT/'scripts/widgets'),*sys.path]):
            from android_v2.layouts import generated
        with tempfile.TemporaryDirectory() as t:
            res=Path(t);generated(res,{'schedule':'Расписание'})
            square=ET.parse(res/'layout/v2_widget_square_schedule.xml').getroot()
            ids={v.get(A+'id') for v in square.iter()}
            self.assertIn('@+id/v2_kicker',ids)
            self.assertIn('@+id/v2_rows',ids)
            self.assertNotIn('@+id/v2_rail',ids)
            self.assertNotIn('@+id/v2_number',ids)
            row=ET.parse(res/'layout/v2_widget_square_row.xml').getroot()
            self.assertEqual(row.get(A+'minHeight'),'28dp')
            self.assertEqual(row.get(A+'layout_marginTop'),'2dp')
            for tx in row.iter('TextView'):
                self.assertEqual(tx.get(A+'fontFamily'),'sans-serif')
        renderer=(ROOT/'scripts/widgets/android_v2/native/JournalWidgetRenderV2.java').read_text()
        self.assertIn('count=min(4,actual.size())',renderer)
        self.assertIn('if(lessonRow(row))actual.add(row)',renderer)
        self.assertIn('lessonList(kind)?4:7',renderer)
        self.assertIn('wide?min(lessonList(kind)?4:3',renderer)
        self.assertIn('!(w<245&&h<=225)',renderer)
        self.assertIn('boolean art=!strict&&!token.equals("solid")',renderer)
        self.assertNotIn('drawText(',renderer)

    def test_four_normal_lesson_rows_reserve_actual_pixel_geometry(self):
        with patch.object(sys,'path',[str(ROOT/'scripts/widgets'),*sys.path]):
            from android_v2.layouts import generated
        with tempfile.TemporaryDirectory() as t:
            res=Path(t);generated(res,{'now':'Сейчас','schedule':'Расписание'})
            row=ET.parse(res/'layout/v2_widget_lesson_row.xml').getroot()
            original=ET.parse(res/'layout/v2_widget_row.xml').getroot()
            action=ET.parse(res/'layout/v2_widget_action_row.xml').getroot()
            self.assertEqual(row.get(A+'minHeight'),'36dp')
            self.assertEqual(row.get(A+'layout_marginBottom'),'2dp')
            self.assertEqual(original.get(A+'layout_marginBottom'),'3dp')
            self.assertEqual(action.get(A+'minHeight'),'48dp')
            self.assertEqual([e.get(A+'id') for e in row.iter('TextView')],
                             ['@+id/v2_lead','@+id/v2_row_title','@+id/v2_tail'])
        renderer=(ROOT/'scripts/widgets/android_v2/native/JournalWidgetRenderV2.java').read_text()
        self.assertIn('lessonCapacityPixels(pane,footer,summary,ui(c,3),ui(c,36),ui(c,2),wide)',renderer)
        self.assertIn('int pane=ui(c,h)-2*ui(c,pad)',renderer)
        self.assertIn('displayLine(c,nm,(int)numberSize,m.timed)',renderer)
        self.assertIn('int footer=lessonFooter(c,m,bodyW,tiles',renderer)
        self.assertIn('(ui(c,36)-2)/c.getResources().getDisplayMetrics().density',renderer)
        self.assertIn('Measured leadFit=measured(c,new String[]{leadText}',renderer)
        self.assertIn('tailFit=measured(c,new String[]{tailText}',renderer)
        probe=(ROOT/'scripts/acceptance/Probe.java').read_text()
        self.assertIn('clippedPaintDetails',probe)
        self.assertIn('x2>parent.getWidth()+1||y1< -1||y2>parent.getHeight()+1',probe)
        self.assertIn('counts.optInt("clippedPaint")==0',probe)

    def test_native_motif_editor_has_one_choice_and_derived_legacy_flag(self):
        editor=(ROOT/'scripts/widgets/android_v2/native/JournalWidgetConfigureV2.java').read_text()
        self.assertIn('motifs=spin(patternLabels)',editor)
        self.assertIn('motifs.setContentDescription("Узор фона")',editor)
        self.assertIn('addGroup(body,"Отображение",1,2,3)',editor)
        self.assertIn('o.put("motif",pattern);o.put("illustration",!pattern.equals("solid"))',editor)
        self.assertIn('boolean protectedSurface=lock||switches[4].isChecked()',editor)
        self.assertIn('motifs.setEnabled(!protectedSurface)',editor)
        self.assertIn('motifs.setSelection(configuredMotifSelection(cfg))',editor)
        self.assertIn('return Math.max(0,Arrays.asList(MOTIFS).indexOf(motif(cfg)))',editor)
        self.assertNotIn('motifs.setSelection(lock?',editor)
        availability=editor.split('private void syncMotifAvailability(){',1)[1].split('private void invalidatePreview',1)[0]
        self.assertNotIn('setSelection(',availability)
        self.assertIn('motifHint.setVisibility(protectedSurface?View.VISIBLE:View.GONE)',availability)
