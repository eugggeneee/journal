"""Tests for the native probe harness, not substitutes for launcher evidence."""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from xml.etree import ElementTree as ET
import sys

from PIL import Image,ImageDraw

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/acceptance'))
import cases_v2
import prepare
import verify

class WidgetProbeV2Tests(unittest.TestCase):
    def test_alpha_only_system_glyph_is_visible_but_blank_output_is_not(self):
        for shade in (0,255):
            img=Image.new('RGBA',(60,60),(0,0,0,0))
            self.assertFalse(verify.has_visible_content(img))
            ImageDraw.Draw(img).rectangle((25,15,34,44),fill=(shade,shade,shade,255))
            self.assertTrue(verify.has_visible_content(img))
        self.assertFalse(verify.has_visible_content(Image.new('RGB',(60,60),(25,40,55))))
    def test_exact_profiles_and_catalog(self):
        for device in ('iPhone','iPad','pixel_6','pixel_tablet'):
            with self.subTest(device=device):
                rows=cases_v2.manifest(device)
                self.assertEqual(len(rows),len({r['id'] for r in rows}))
                self.assertEqual(set(cases_v2.KINDS),{r['kind'] for r in rows})
                self.assertTrue(all(0<r['width'] and 0<r['height'] for r in rows))
                self.assertEqual(any(r['family']=='xlPad' for r in rows),device=='iPad')
                self.assertEqual(any(r['family']=='standby' for r in rows),device=='iPhone')
                self.assertEqual(any(r['family']=='xlPortrait' for r in rows),device in ('iPad','iPhone'))
    def test_all_supported_apple_families_have_native_maximum_type_cases(self):
        for profile in ('iPhone','iPad'):
            plan=cases_v2.manifest(profile)
            supported=set(cases_v2.IOS)-({'xlPad'} if profile=='iPhone' else {'standby'})
            matrix=[c for c in plan if c['id'].endswith('text-maximum')]
            self.assertEqual(len(matrix),len(cases_v2.KINDS)*len(supported))
            self.assertEqual({(c['kind'],c['family']) for c in matrix},
                             {(k,f) for k in cases_v2.KINDS for f in supported})
            for c in matrix:
                self.assertEqual(c['textScale'],'maximum')
                self.assertEqual(c['case'],'original')
                self.assertEqual(c['options'],cases_v2.DEFAULT)
                self.assertEqual((c['width'],c['height']),cases_v2.IOS[c['family']])
                self.assertEqual(c['locked'],c['family'] in ('circle','rect','inline','standby'))
            for kind in cases_v2.KINDS:
                copy_case=next(c for c in plan if c['id']==kind+'-medium-long-copy')
                self.assertEqual((copy_case['case'],copy_case['textScale']),('original','normal'))
    def test_apple_countdown_and_cache_boundaries_are_truthful(self):
        sets=cases_v2.load_variants()
        for profile in ('iPhone','iPad'):
            plan=cases_v2.manifest(profile)
            ordinary=[c for c in plan if 'expectedReading' in c and c['textScale']=='normal']
            self.assertEqual({(c['family'],c['expectedReading']) for c in ordinary},
                             {(f,v) for f in ('small','medium') for v in ('1','2','3','9','10','35','59','60','1:01','2:00','10:00')})
            self.assertEqual(len(ordinary),22)
            self.assertEqual({(c['family'],c['expectedReading']) for c in plan
                               if 'expectedReading' in c and c['textScale']=='maximum'},
                             {(f,v) for f in ('small','medium') for v in ('60','1:01','10:00')})
            for c in (c for c in plan if 'expectedReading' in c):
                day=sets[c['case']]['home']['days'][cases_v2.PRIVATE_DAY]
                stamp=day['startMs']+c['minute']*cases_v2.MS
                slot=day['slots'][0]
                # Independent distance to known first slot or its break.
                self.assertLess(stamp,slot['breakStartMs'])
                end=slot['startMs'] if stamp<slot['startMs'] else slot['breakStartMs']
                delta=(end-stamp)//cases_v2.MS
                required=c['expectedReading']
                if ':' in required:
                    h,m=map(int,required.split(':'))
                    self.assertGreater(delta,60)
                    self.assertEqual((h,m),divmod(delta,60))
                else:
                    self.assertLessEqual(delta,60)
                    self.assertEqual(int(required),delta)
                self.assertEqual(c['options'],cases_v2.DEFAULT)
            freshness=[c for c in plan if 'expectedCache' in c]
            self.assertEqual({(c['kind'],c['expectedCache']) for c in freshness},
                             {(k,b) for k in ('now','schedule') for b in (True,False)})
            for c in freshness:
                day=sets[c['case']]['home']['days'][cases_v2.PRIVATE_DAY]
                age=day['startMs']+c['minute']*cases_v2.MS-day['verifiedAtMs']
                self.assertEqual(c['expectedCache'],age>=20*cases_v2.MS)
        for profile in ('pixel_6','pixel_tablet'):
            self.assertEqual(len(cases_v2.manifest(profile)),315)
            self.assertFalse(any('expectedReading' in c or 'expectedCache' in c
                                 for c in cases_v2.manifest(profile)))
    def test_native_boundaries_require_exact_values_not_missing_or_coerced(self):
        for case,passing,invalid in [
            ({'id':'timer','expectedReading':'10:00'},{'actualReading':'10:00'},
             ({},{'actualReading':'10:0'},{'actualReading':10})),
            ({'id':'cached','expectedCache':True},{'actualCache':True},
             ({},{'actualCache':False},{'actualCache':1})),
            ({'id':'fresh','expectedCache':False},{'actualCache':False},
             ({},{'actualCache':True},{'actualCache':0}))]:
            self.assertEqual(verify.boundary_proof(case,passing),
                             {k:v for k,v in case.items() if k!='id'})
            for row in invalid:
                with self.assertRaisesRegex(ValueError,'missing or wrong native'):
                    verify.boundary_proof(case,row)
        self.assertEqual(verify.boundary_proof({'id':'unmodified'},{}),{})
    def test_true_input_and_protected_twins(self):
        sets=cases_v2.load_variants()
        for scope in ('home','lock'):
            expected=json.loads((ROOT/'test/fixtures/widgets/v2'/(scope+'.json')).read_text())
            self.assertEqual(sets['original'][scope],expected)
        self.assertNotEqual(sets['original']['home'],sets['privateTwin']['home'])
        self.assertEqual(sets['original']['lock'],sets['privateTwin']['lock'])
        self.assertNotIn('СЕКРЕТНАЯ_ЗАПИСЬ_A19',json.dumps(sets['privateTwin']['lock'],ensure_ascii=False))
        self.assertFalse(sets['noGroup']['home']['personalAllowed'])
    def test_same_size_gallery_does_not_replace_long_name_stress_fixture(self):
        data=cases_v2.load_variants()
        long=data['original']['home']['days'][cases_v2.PRIVATE_DAY]['slots'][0]['entries'][0]['subject']
        self.assertGreater(len(long),80)
        self.assertNotEqual(data['showcase']['home'],data['original']['home'])
        self.assertEqual(data['showcase']['lock'],data['privateTwin']['lock'])
        for profile in ('pixel_6','pixel_tablet','iPhone','iPad'):
            plan=cases_v2.manifest(profile)
            self.assertTrue(all(c['case']=='showcase' for c in plan if c['id'].endswith('-dark')))
            self.assertTrue(all(c['case']=='original' for c in plan if c['id'].endswith('text-maximum')))
    def test_default_and_each_option_isolated(self):
        d=cases_v2.manifest('pixel_6')
        for k in cases_v2.KINDS:
            baseline=next(c for c in d if c['id']==k+'-4x2-dark')['options']
            self.assertEqual(baseline['color'],'dark')
            self.assertFalse(baseline['hidePersonal'])
            for c in (c for c in d if c['id'].startswith(k+'-option-')):
                diff=[f for f in baseline if baseline[f]!=c['options'][f]]
                self.assertEqual(diff,[c['id'].split('-option-')[1]])
    def test_no_fake_missing_lessons(self):
        b=cases_v2.bundle()
        for item in b['railCases']:
            day=b['railDays'][item['signature']]
            visibleNumbers=[int(p['id'][5:]) for p in item['parts'] if p['id'].startswith('node-')]
            self.assertEqual(visibleNumbers,[s['number'] for s in day['slots']])
            self.assertLessEqual(len([s for s in item['parts'] if s['selected']]),1)
            if day['slots']:
                self.assertAlmostEqual(item['parts'][-1]['x']+item['parts'][-1]['w'],item['width'],places=3)
    def test_predecessor_installer_does_not_depend_on_new_types(self):
        with tempfile.TemporaryDirectory() as path:
            root=Path(path); debug=root/'android/app/src/debug';debug.mkdir(parents=True)
            file=debug/'AndroidManifest.xml';file.write_text('<manifest/>')
            for _ in range(2):prepare.android(root,predecessor=True)
            tree=ET.parse(file)
            acts=[a.get('{'+prepare.NS+'}name') for a in tree.findall('.//activity')]
            self.assertEqual(acts,['eugggeneee.journal.PinBeforeV2'])
            self.assertEqual([p.name for p in debug.rglob('*.java')],['PinBeforeV2.java'])
            self.assertFalse((debug/'assets/journal-widget-probe.json').exists())
    def test_os_screenshot_proof_rejects_stale_or_other_configure_activity(self):
        from configure_check import require_editor
        nodes='<hierarchy><node package="eugggeneee.journal" text="Виджеты Journal"/><node package="eugggeneee.journal" text="Расписание"/><node package="eugggeneee.journal" content-desc="Предпросмотр виджета"/></hierarchy>'
        with tempfile.TemporaryDirectory() as path:
            xml=Path(path)/'only-parser-test.xml';xml.write_text(nodes)
            require_editor(xml,'schedule')
            with self.assertRaises(ValueError):require_editor(xml,'now')
            xml.write_text(nodes.replace('eugggeneee.journal','android.launcher'))
            with self.assertRaises(ValueError):require_editor(xml,'schedule')
    def test_bound_host_requires_actual_child_and_composite_not_stale(self):
        with tempfile.TemporaryDirectory() as t:
            d=Path(t);mock=Image.new('RGBA',(120,80),'navy');ImageDraw.Draw(mock).rectangle((31,12,70,55),fill='white')
            mock.save(d/'bound-direct-reference.png');mock.save(d/'bound-child.png')
            container=Image.new('RGBA',(132,92));container.paste(mock,(6,6));container.save(d/'bound-host.png')
            (d/'bound-proof.json').write_text(json.dumps(dict(states=['noGroup','showcase'],matchedVisibleLabels=True,
                clockMs=1798005000000,childX=6,childY=6,width=120,height=80)))
            self.assertEqual(verify.bound_host_proof(d)['cases'],['noGroup','showcase'])
            wrong=Image.new('RGBA',mock.size,'white');wrong.save(d/'bound-child.png')
            with self.assertRaisesRegex(ValueError,'different Android bound child'):verify.bound_host_proof(d)
            mock.save(d/'bound-child.png');container.paste(wrong,(6,6));container.save(d/'bound-host.png')
            with self.assertRaisesRegex(ValueError,'different Android bound host composition'):verify.bound_host_proof(d)
    def test_ui_budget_never_accepts_anr_threshold_or_partial_operation_count(self):
        with tempfile.TemporaryDirectory() as t:
            d=Path(t);f=d/'ui-budget.json'
            for ms,steps,valid in [(3999,327,True),(4000,327,False),(-1,327,False),(170,314,False)]:
                f.write_text(json.dumps(dict(maxUiMs=ms,steps=steps,deadlineMs=4000)))
                if valid:self.assertEqual(verify.require_ui_budget(d,315)['maxUiMs'],3999)
                else:
                    with self.assertRaisesRegex(ValueError,'blocked Android'):verify.require_ui_budget(d,315)
    def test_missing_case_is_not_verified(self):
        with tempfile.TemporaryDirectory() as path:
            d=Path(path)/'pixel_6';d.mkdir();(d/'rows.json').write_text('[]')
            with self.assertRaisesRegex(ValueError,'missing/duplicate/unexpected'):
                verify.verify(d,'0'*40)
    def test_design_or_flutter_export_is_not_accepted_as_native(self):
        with tempfile.TemporaryDirectory() as path:
            d=Path(path)/'iPhone';d.mkdir();sample=cases_v2.manifest('iPhone')[0]
            fake=sample|dict(png=sample['id']+'.png',renderer='Penpot-export')
            (d/'rows.json').write_text(json.dumps([fake]))
            with patch.object(verify,'manifest',return_value=[sample]),self.assertRaisesRegex(ValueError,'wrong provenance'):
                verify.verify(d,'0'*40)
if __name__=='__main__':unittest.main()
