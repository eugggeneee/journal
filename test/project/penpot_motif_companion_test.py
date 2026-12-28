"""Synthetic geometry/integrity tests; these pixels are never native evidence."""
from copy import deepcopy
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
import uuid
import zipfile
from PIL import Image

sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'scripts/project'))
import penpot_motif_companion as c
from append_beta23 import ROOT,encode,digest
from penpot_beta25_gate import verify_shapes


class CompanionTest(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup);self.root=Path(self.temp.name)
        self.base=self.root/'base.penpot';fid=str(uuid.uuid4());meta=dict(id=fid,name='Synthetic base',features=['fdata/shape-data-type'])
        with zipfile.ZipFile(self.base,'w') as z:
            z.writestr('manifest.json',encode(dict(type='penpot/export-files',version=1,files=[meta])))
            z.writestr(f'files/{fid}.json',encode(meta))
            for i in range(95):
                pg=str(uuid.uuid4());z.writestr(f'files/{fid}/pages/{pg}.json',encode(dict(id=pg,name=f'Historical {i}',index=i)))
                z.writestr(f'files/{fid}/pages/{pg}/{ROOT}.json',encode(dict(id=ROOT,shapes=[])))
            z.writestr('objects/history.bin',b'Preserve all original bytes')
        self.original=self.base.read_bytes();self.base_proof=dict(archiveSha256=digest(self.base),archiveBytes=self.base.stat().st_size,pages=95,archiveName=self.base.name)
        self.identity=dict(sourceRevision='a'*40,captureRun=dict(recipe='b'*40))
        self.key=hashlib.sha256(c.serial(dict(source='a'*40,recipe='b'*40,base=digest(self.base),kind='app'))).hexdigest()
        self.rows=[];self.refs={};self.catalog=[]
        for motif in range(1,11):
            s=f'home-supplement-test-expanded-{motif:02d}';origin='baseline' if motif==1 else 'supplement'
            semantic=dict(scene=s,state='test',caption='Synthetic actual state',fixture='Test only',fold='expanded',motif=motif,origin=origin)
            self.catalog.append(semantic)
            for profile in c.PROFILES:
                for theme in c.MODES:
                    k=(profile,s,theme);path=f'{theme}/{s}.png'
                    if origin=='baseline':self.refs[k]=dict(path='base-'+path);continue
                    png=self.root/profile/path;png.parent.mkdir(parents=True,exist_ok=True);Image.new('RGB',(20,40),(motif*20,50,80 if theme=='dark' else 150)).save(png)
                    self.rows.append(dict(profile=profile,theme=theme,path=path,file=png,sha256=digest(png),width=20,height=40,**semantic))
        self.refs_list=[dict(slot=list(k),original=v) for k,v in sorted(self.refs.items())]
    def layout(self):return c.app_pages(self.rows,self.refs,self.catalog,self.key,'2026-12-28T00:00:00Z')
    def test_application_layout_all_slots_and_only_actual_new_rasters(self):
        pages,shapes,images,media,objects=self.layout()
        self.assertEqual(len(pages),1);self.assertEqual(len(images),36);self.assertEqual(len(media),36)
        for page in pages:verify_shapes(shapes[page['id']],page['id'])
        self.assertEqual({(r['profile'],r['path']) for r in images},{(r['profile'],r['path']) for r in self.rows})
        self.assertEqual(pages[0]['sceneCount'],36)
        self.assertTrue(all('file' not in r for r in images))
    def test_missing_or_duplicate_semantic_original_rejected(self):
        with self.assertRaises(ValueError):c.app_pages(self.rows[:-1],self.refs,self.catalog,self.key,'stamp')
        with self.assertRaises(ValueError):c.app_pages([*self.rows,self.rows[0]],self.refs,self.catalog,self.key,'stamp')
    def test_roundtrip_companion_keeps_exact_base_and_rejects_tamper(self):
        out=self.root/'out';out.mkdir()
        result=c.write_companion(self.base,self.base_proof,self.identity,'app',self.layout(),self.rows,self.refs_list,{},out,'2026-12-28T00:00:00Z')
        self.assertEqual(self.base.read_bytes(),self.original);self.assertEqual(result['pages'],2);self.assertEqual(result['newImages'],36)
        z=out/result['name'];m=json.loads(z.with_name(z.stem+'-captures.json').read_text())
        self.assertEqual(c.verify_companion(z,m,self.rows,self.refs_list,self.base,self.base_proof,self.identity),2)
        changed=deepcopy(m);changed['images'][0]['sha256']='f'*64
        with self.assertRaisesRegex(ValueError,'inventory'):c.verify_companion(z,changed,self.rows,self.refs_list,self.base,self.base_proof,self.identity)
        changed=deepcopy(m);changed['baseReferences']=[]
        with self.assertRaisesRegex(ValueError,'base-reference'):c.verify_companion(z,changed,self.rows,self.refs_list,self.base,self.base_proof,self.identity)
        self.assertEqual(self.base.read_bytes(),self.original)

if __name__=='__main__':unittest.main()
