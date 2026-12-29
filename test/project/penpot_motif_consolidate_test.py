import copy
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
import zipfile

from PIL import Image

ROOT_DIR = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT_DIR/'scripts/project'))
from penpot_records import ROOT, add_record, digest, frame, image_shape, uid
import penpot_motif_consolidate as consolidate


class CurrentOnlyMotifTest(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.root=Path(self.temp.name)
        self.addCleanup(self.temp.cleanup)
        self.png=self.root/'exact.png'
        Image.new('RGBA',(8,16),'red').save(self.png)
        self.h=digest(self.png)
        self.other=self.root/'historical.png'
        Image.new('RGBA',(8,16),'blue').save(self.other)
        self.primary=self.root/'primary.penpot'
        self.p=self.make_layout('primary',self.png,'primary-frame')
        self.old=self.make_layout('old',self.other,'historical-frame')
        self.new=self.make_layout('addition',self.png,'supplemental-frame')
        self.write_primary()
        self.cap=dict(basePages=1,newPages=1,pages=self.p[0],images=self.p[2],nativeImageCount=1,widgetImageCount=0)
        self.base=dict(archiveSha256=digest(self.primary),archiveBytes=self.primary.stat().st_size)
        self.identity={'sourceRevision':'fixture'}
        self.ref={k:self.p[2][0][k] for k in ('profile','path','sha256','width','height','pageId','imageId','objectId')}

    def make_layout(self,key,png,path):
        pg, fid, sid, mid, oid=[uid(key,part) for part in ('page','frame','image','media','object')]
        root=frame(ROOT,pg,ROOT,ROOT,'Root Frame',0,0,.01,.01)
        parent=frame(fid,pg,ROOT,ROOT,'Fixture',0,0,20,30)
        img=image_shape(sid,pg,fid,path,1,1,8,16,mid,(8,16))
        root['shapes']=[fid];parent['shapes']=[sid]
        pages=[dict(id=pg,index=0,name=key,sceneCount=1)]
        shapes={pg:{ROOT:root,fid:parent,sid:img}}
        rows=[dict(profile='fixture',path=path,sha256=digest(png),width=8,height=16,pageId=pg,
                   frameId=fid,imageId=sid,mediaId=mid,objectId=oid,x=1,y=1,frameWidth=8,frameHeight=16)]
        media={mid:dict(id=mid,width=8,height=16,mediaId=oid,mtype='image/png')}
        objects={oid:(png,digest(png))}
        return pages,shapes,rows,media,objects

    def write_primary(self):
        file_id=uid('primary','file')
        prefix='files/'+file_id+'/'
        doc=dict(id=file_id,name='Old source',features=[])
        with zipfile.ZipFile(self.primary,'w') as z:
            add_record(z,'manifest.json',dict(type='penpot/export-files',version=1,files=[doc],relations=[]))
            add_record(z,prefix.rstrip('/')+'.json',doc)
            for i,layout in enumerate((self.p,self.old)):
                for p in layout[0]:
                    n=prefix+'pages/'+p['id'];add_record(z,n+'.json',dict(id=p['id'],index=i,name=p['name']))
                    for sid,shape in layout[1][p['id']].items():
                        add_record(z,n+'/'+sid+'.json',shape)
                for mid,m in layout[3].items():add_record(z,prefix+'media/'+mid+'.json',m)
                for oid,(path,_) in layout[4].items():
                    add_record(z,'objects/'+oid+'.json',dict(id=oid,contentType='image/png',size=path.stat().st_size))
                    add_record(z,'objects/'+oid+'.png',path)

    def build(self,name,layout=None,ref=None,limit=consolidate.MAX_BYTES):
        return consolidate.assemble(self.primary,self.cap,self.base,self.identity,
                    [self.new if layout is None else layout],
                    {'app':{('fixture','alias'):self.ref if ref is None else ref}},
                    {'app':{'verified':'fixture'}},self.root/name,limit=limit)

    def test_only_current_pages_exact_dedup_and_repeatable(self):
        a,b=self.build('a'),self.build('b')
        self.assertEqual(a,b)
        self.assertEqual(a['excludedHistoricalPages'],1)
        self.assertEqual([p['name'] for p in a['pages']],['primary','addition'])
        self.assertEqual(a['uniqueObjects'],1)
        self.assertEqual(len(a['images']),2)
        self.assertEqual(a['baseReferences'][0]['original']['objectId'],a['images'][0]['objectId'])
        self.assertEqual(a['images'][0]['objectId'],a['images'][1]['objectId'])
        with zipfile.ZipFile(self.root/'a/current.penpot') as z:
            self.assertIsNone(z.testzip())
            pngs=[n for n in z.namelist() if n.endswith('.png')]
            self.assertEqual(len(pngs),1)
            self.assertEqual(hashlib.sha256(z.read(pngs[0])).hexdigest(),self.h)
            self.assertNotIn(self.old[0][0]['id'],' '.join(z.namelist()))

    def test_wrong_reference_cap_and_tampered_primary_fail_closed(self):
        ref=dict(self.ref,sha256='f'*64)
        with self.assertRaisesRegex(ValueError,'exact current primary'):self.build('wrong',ref=ref)
        with self.assertRaisesRegex(ValueError,'asset cap'):self.build('cap',limit=30)
        self.assertFalse((self.root/'wrong').exists())
        self.assertFalse((self.root/'cap').exists())
        with self.primary.open('ab') as f:f.write(b'tamper')
        with self.assertRaisesRegex(ValueError,'Primary bytes changed'):self.build('tampered')
        self.assertFalse((self.root/'tampered').exists())

    def test_colliding_object_uuid_with_different_bytes_fails(self):
        layout=self.make_layout('different',self.other,'alternate')
        row=layout[2][0]; prior=row['objectId']; shared=self.p[2][0]['objectId']
        row['objectId']=shared;layout[3][row['mediaId']]['mediaId']=shared
        layout[4][shared]=layout[4].pop(prior)
        with self.assertRaisesRegex(ValueError,'Object UUID collision'):self.build('collision',layout=layout)

    def test_unmanifested_raster_does_not_pass(self):
        layout=copy.deepcopy(self.new);layout[2].clear()
        with self.assertRaisesRegex(ValueError,'Unmanifested/missing'):self.build('missing',layout=layout)

    def test_native_dimensions_must_equal_actual_png(self):
        layout=copy.deepcopy(self.new)
        row=layout[2][0];row['width']=7;row['frameWidth']=7
        image=layout[1][row['pageId']][row['imageId']]
        # All manifest/media geometry agrees with the forged dimension;
        # only parsing the original PNG proves the mismatch.
        image['width']=7;image['fills'][0]['fillImage']['width']=7
        layout[3][row['mediaId']]['width']=7
        with self.assertRaisesRegex(ValueError,'Raster binding changed'):self.build('dimensions',layout=layout)

    def test_semantic_duplicate_cannot_hide_behind_distinct_uuid(self):
        layout=copy.deepcopy(self.new)
        layout[2][0]['path']=self.p[2][0]['path']
        with self.assertRaisesRegex(ValueError,'semantic slot'):self.build('dup-slot',layout=layout)
