"""Strict, non-OCR guards on actual iOS Layout placement and native copy receipts."""
import copy
from pathlib import Path
import sys
import unittest

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/acceptance'))
import verify

def specimen(kind='now',family='large',scale='normal',required=True,reading=True,rail=True,rows=True,roles=None):
    if roles is None:
        roles=['viewport','head','reading','rail','metricValue','hint','row-0']
    case={'id':'fixture','kind':kind,'family':family,'textScale':scale,'requiresLayoutAudit':required}
    row={'layoutProof':dict(count=len(roles),roles=roles,violations=[],required=required,
                            modelHasReading=reading,modelHasHint=True,modelHasRail=rail,modelHasRows=rows)}
    return case,row

class NativeWidgetLayoutTests(unittest.TestCase):
    def test_all_apple_families_require_measurement_except_system_inline(self):
        import cases_v2
        for profile in ('iPhone','iPad'):
            plan=cases_v2.manifest(profile)
            for case in plan:
                self.assertIs(case.get('requiresLayoutAudit'),case['family']!='inline')
            for kind in cases_v2.KINDS:
                families={c['family'] for c in plan if c['kind']==kind}
                for family in families:
                    self.assertTrue(any(c['kind']==kind and c['family']==family and c['textScale']=='normal' for c in plan))
                    self.assertTrue(any(c['kind']==kind and c['family']==family and c['textScale']=='maximum' for c in plan))

    def test_exact_native_placement_required_and_no_overlap_allowed(self):
        case,row=specimen()
        self.assertEqual(verify.native_layout_proof(case,row),row)
        for change in (
                {'count':0},{'roles':[]},{'required':False},{'count':True},
                {'violations':['reading extends below viewport']},
                {'roles':['viewport','head','rail','row-0']},
                {'roles':['viewport','reading','rail','row-0']},
                {'roles':['viewport','head','reading','row-0']},
                {'roles':['head','reading','rail','metricValue','hint','row-0']},
                {'roles':['viewport','head','reading','rail','hint','row-0']},
                {'roles':['viewport','head','reading','rail','metricValue','row-0']},
                {'roles':['viewport','head','reading','rail','head']},
                {'roles':['head','reading','rail','fake']},
                {'modelHasReading':1}):
            candidate=copy.deepcopy(row);candidate['layoutProof'].update(change)
            with self.subTest(change=change),self.assertRaises(ValueError):
                verify.native_layout_proof(case,candidate)
        with self.assertRaisesRegex(ValueError,'missing native placement ledger'):
            verify.native_layout_proof(case,{})
    def test_exact_expected_numeric_reading_cannot_claim_no_readout(self):
        case,row=specimen();case['expectedReading']='10:00'
        row['layoutProof']['modelHasReading']=False
        with self.assertRaisesRegex(ValueError,'readout presence contradicts fixture'):
            verify.native_layout_proof(case,row)
        # A true no-data state doesn't need a fictitious numeral.
        case,row=specimen(kind='now',family='small',scale='maximum',reading=False,rail=False,rows=False,roles=['viewport','head','hint'])
        case['expectedMeaning']={'reading':''}
        self.assertEqual(verify.native_layout_proof(case,row),row)
    def test_accessory_and_actions_require_useful_measured_regions(self):
        c,r=specimen(family='rect',scale='maximum',roles=['accessoryContext','accessoryPrimary'])
        self.assertEqual(verify.native_layout_proof(c,r),r)
        r['layoutProof']['roles']=['head']
        with self.assertRaisesRegex(ValueError,'missing critical'):
            verify.native_layout_proof(c,r)
        c,r=specimen(kind='actions',family='medium',scale='maximum',rail=False,roles=['viewport','head','actions'])
        self.assertEqual(verify.native_layout_proof(c,r),r)
        r['layoutProof']['roles']=['viewport','head','row-0']
        self.assertEqual(verify.native_layout_proof(c,r),r)
        r['layoutProof']['roles']=['viewport','head']
        with self.assertRaisesRegex(ValueError,'missing critical'):
            verify.native_layout_proof(c,r)
        c,r=specimen(kind='actions',family='small',scale='maximum',rail=False,roles=['viewport','head'])
        self.assertEqual(verify.native_layout_proof(c,r),r) # useful single tap hub
    def test_inline_production_copy_uses_numeric_value_once(self):
        for kind,actual,reading,unit,title,wrong in (
            ('schedule','3 пары','3','пары','3 пары до 18:30','3 пары до 18:30 3 пары'),
            ('actions','Пара № 1','1','номер пары','Пара № 1','Пара № 1 1 номер пары'),
            ('now','1:01 ч:мин','1:01','ч:мин','Пара № 1','1:01 ч:мин 1:01 ч:мин'),
            ('grades','Данные скрыты','','','Данные скрыты','6 Данные скрыты')):
            c,r=specimen(kind=kind,family='inline',scale='maximum',required=False,reading=bool(reading),roles=[])
            r['inlineProof']=dict(actual=actual,reading=reading,unit=unit,title=title)
            self.assertEqual(verify.native_layout_proof(c,r),r)
            with self.subTest(kind=kind):
                r['inlineProof']['actual']=wrong
                with self.assertRaisesRegex(ValueError,'duplicated or wrong'):
                    verify.native_layout_proof(c,r)
                del r['inlineProof']
                with self.assertRaisesRegex(ValueError,'missing actual'):
                    verify.native_layout_proof(c,r)
    def test_native_semantics_require_exact_partial_string_map(self):
        meaning={'title':'Срок сегодня','reading':'1','unit':'задание','row0':'Сегодня | Отчёт','rowCount':'1','statsCount':'0'}
        c={'id':'semantic','expectedMeaning':meaning}
        self.assertEqual(verify.boundary_proof(c,{'actualMeaning':meaning}),{'expectedMeaning':meaning})
        bads=({}, {'actualMeaning':{**meaning,'reading':1}}, {'actualMeaning':{**meaning,'reading':'2'}},
              {'actualMeaning':{**meaning,'extra':'unknown'}}, {'actualMeaning':{'title':'Срок сегодня'}})
        for row in bads:
            with self.assertRaisesRegex(ValueError,'wrong real native semantic copy'):
                verify.boundary_proof(c,row)
        with self.assertRaisesRegex(ValueError,'wrong real native semantic copy'):
            verify.boundary_proof({'id':'bad','expectedMeaning':{'unknown':'x'}},{'actualMeaning':{'unknown':'x'}})
        c={'id':'date','expectedDeviceDate':'2026-12-23'}
        self.assertEqual(verify.boundary_proof(c,{'actualDeviceDate':'2026-12-23'}),{'expectedDeviceDate':'2026-12-23'})
        for row in ({},{'actualDeviceDate':'2026-12-22'}):
            with self.assertRaisesRegex(ValueError,'wrong native actualDeviceDate'):
                verify.boundary_proof(c,row)

if __name__=='__main__':unittest.main()
