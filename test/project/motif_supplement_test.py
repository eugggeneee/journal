"""Supplement test fixtures; synthetic PNGs are unit tests, never atlas evidence."""
from copy import deepcopy
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
from PIL import Image

sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'scripts/acceptance'))
import cases_v2
import motif_supplement as s


class PlanTest(unittest.TestCase):
    def test_exact_missing_only_matrix_all_devices(self):
        totals=0
        for d in s.DEVICES:
            base=cases_v2.manifest(d);before=deepcopy(base)
            plan,groups,new=s.plan_device(base,d)
            self.assertEqual(base,before)
            self.assertEqual(len(plan),s.BASE[d]+s.MISSING[d]);self.assertEqual(len(new),s.MISSING[d])
            self.assertEqual(len(groups),7*2*s.FAMILY_COUNTS[d]);totals+=len(new)
            self.assertEqual(len({c['id'] for c in plan}),len(plan))
            by_id={c['id']:c for c in plan}; old_ids={c['id'] for c in base}
            self.assertFalse(old_ids.intersection(new))
            for old in before:
                c=by_id[old['id']]; self.assertEqual({k:v for k,v in c.items() if k!='expectedMotif'},
                                                      {k:v for k,v in old.items() if k!='expectedMotif'})
                if 'expectedMotif' in old:self.assertEqual(c['expectedMotif'],old['expectedMotif'])
                if old['locked'] or old['mode']!='full':self.assertEqual(c,old)
            for key,choices in groups.items():
                self.assertEqual(set(choices),set(s.MOTIFS))
                for motif,ident in choices.items():
                    c=by_id[ident]; self.assertEqual(s.group_of(c),key);self.assertEqual(c['expectedMotif'],motif)
                    self.assertFalse(c['locked']);self.assertEqual(c['mode'],'full');self.assertEqual(c['textScale'],'normal')
                    self.assertEqual(c['options']['color'],c['theme'])
                    if ident in new:self.assertEqual(c['options']['motif'],motif)
        self.assertEqual(totals,3044)

    def test_reject_incomplete_or_duplicate_public_source_plan(self):
        old=cases_v2.manifest('iPhone')
        with self.assertRaises(ValueError):s.plan_device(old[:-1],'iPhone')
        with self.assertRaises(ValueError):s.plan_device([*old[:-1],old[0]],'iPhone')
        bad=deepcopy(old); primary=next(c for c in bad if c['id']=='now-small-light');primary['locked']=True
        with self.assertRaises(ValueError):s.plan_device(bad,'iPhone')


class ComparisonTest(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup);self.folder=Path(self.temp.name)
        self.key=('now','medium','dark');self.groups={self.key:{m:'choice-'+m for m in s.MOTIFS}}
        self.plan=[];self.full={'captures':[]};self.raw=[]
        for i,m in enumerate(s.MOTIFS):
            ident=self.groups[self.key][m]; opt={'motif':m,'color':'dark'}
            c=dict(id=ident,kind='now',family='medium',theme='dark',expectedMotif=m,options=opt,
                   case='showcase',mode='full',textScale='normal',locked=False,minute=510)
            self.plan.append(c);png=self.folder/(ident+'.png');Image.new('RGBA',(7,5),(i*17,20,30,255)).save(png)
            self.full['captures'].append(dict(id=ident,expectedMotif=m,settings=opt,sha256=s.sha_file(png),pixels=[7,5],renderer='test-fixture'))
            self.raw.append(dict(id=ident,actualMotif=m))
        self.missing=[self.groups[self.key]['10'],self.groups[self.key]['solid']]
        self.write_raw()
    def write_raw(self):(self.folder/'rows.json').write_text(json.dumps(self.raw))
    def verify(self):return s.comparison_rows(self.folder,self.full,self.plan,self.groups,self.missing)
    def test_complete_real_pixel_distinctness_oracle_and_missing_only_output(self):
        rows,proof=self.verify();self.assertEqual({r['id'] for r in rows},set(self.missing));self.assertEqual(len(proof[0]['choices']),11)
        self.assertEqual(len({r['rgbaSha256'] for r in proof[0]['choices']}),11)
    def test_equal_pixels_with_different_png_bytes_rejected(self):
        first=self.folder/(self.raw[0]['id']+'.png');second=self.folder/(self.raw[1]['id']+'.png')
        from PIL.PngImagePlugin import PngInfo
        info=PngInfo();info.add_text('test','different metadata')
        with Image.open(first) as im:im.save(second,pnginfo=info)
        self.full['captures'][1]['sha256']=s.sha_file(second)
        self.assertNotEqual(s.sha_file(first),s.sha_file(second))
        with self.assertRaisesRegex(ValueError,'Duplicate native RGBA'):self.verify()
    def test_wrong_motif_dimensions_digest_or_missing_row_rejected(self):
        self.raw[0]['actualMotif']='solid';self.write_raw()
        with self.assertRaisesRegex(ValueError,'Wrong actual native motif'):self.verify()
        self.raw[0]['actualMotif']='01';self.write_raw();self.full['captures'][0]['pixels']=[8,5]
        with self.assertRaisesRegex(ValueError,'extent mismatch'):self.verify()
        self.full['captures'][0]['pixels']=[7,5];self.full['captures'][0]['sha256']='a'*64
        with self.assertRaisesRegex(ValueError,'digest changed'):self.verify()
        self.raw.pop();self.write_raw()
        with self.assertRaisesRegex(ValueError,'case set mismatch'):self.verify()

if __name__=='__main__':unittest.main()
