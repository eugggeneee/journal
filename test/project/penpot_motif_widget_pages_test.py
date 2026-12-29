"""Synthetic page integrity/geometry tests; no synthetic image is release evidence."""
from __future__ import annotations

from collections import Counter
from copy import deepcopy
import hashlib
import importlib.util
import math
import os
from pathlib import Path
import sys
import tempfile
import unittest
import uuid

from PIL import Image

ROOT=Path(__file__).resolve().parents[2]
RECIPE=Path(os.environ.get('JOURNAL_MOTIF_RECIPE',ROOT)).resolve()
APP=Path(os.environ.get('JOURNAL_MOTIF_RELEASE_APP',ROOT)).resolve()
sys.path[:0]=[str(ROOT/'scripts/project'),str(RECIPE/'scripts/project')]
import penpot_motif_widget_pages as w
from penpot_records import ROOT as PAGE_ROOT, digest, uid
from penpot_current_gate import verify_shapes

KEY='1'*64
STAMP='2026-12-28T00:00:00Z'


def load(name,path):
    s=importlib.util.spec_from_file_location(name,path);m=importlib.util.module_from_spec(s);s.loader.exec_module(m);return m


def identity(*parts):return str(uuid.uuid5(uuid.NAMESPACE_URL,'/'.join(parts)))


def synthetic_dims(fam):
    sizes={'small':(32,32),'medium':(68,32),'large':(68,70),'xlPortrait':(68,110),'xlPad':(144,68),
           '2x1':(36,19),'2x2':(36,36),'4x1':(72,19),'4x2':(72,36),'4x4':(72,76),
           '4x6':(72,112),'tablet':(144,68)}
    return sizes[fam]


class WidgetMotifPagesTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp=tempfile.TemporaryDirectory();cls.addClassCleanup(cls.temp.cleanup);cls.root=Path(cls.temp.name)
        cls.rows=[];cls.refs={}
        known,new=w.expected_slots()
        for (device,family,kind,theme,motif),path in known.items():
            width,height=synthetic_dims(family)
            cls.refs[device,family,kind,theme,motif]=dict(profile=device,path=path,width=width,height=height,
                sha256=hashlib.sha256((device+path).encode()).hexdigest(),pageId=identity(device,'base-page'),
                imageId=identity(device,path,'base-image'),objectId=identity(device,path,'base-object'))
        for i,(slot,ident) in enumerate(new.items(),1):
            device,family,kind,theme,motif=slot;size=synthetic_dims(family)
            # Native-size inequalities also exercise fit of tall/wide images;
            # these are synthetic unit-test pixels, explicitly not evidence.
            if i==1:size=(988,1100)
            elif i==2:size=(1440,680)
            path=cls.root/device/(ident+'.png');path.parent.mkdir(exist_ok=True)
            with Image.new('RGBA',size,(i%256,i//256,30 if theme=='light' else 200,255)) as image:
                image.save(path);rgba=hashlib.sha256(image.tobytes()).hexdigest()
            cls.rows.append(dict(profile=device,family=family,kind=kind,theme=theme,actualMotif=motif,id=ident,path=path.name,file=path,
                sha256=digest(path),rgbaSha256=rgba,width=size[0],height=size[1],fixture='showcase',minute=510,
                renderer='SwiftUI-ImageRenderer' if device in ('iPhone','iPad') else 'RemoteViews-applied',
                renderMode='full',textScale='normal',locked=False,supplemental=False,sourceRevision=w.SOURCE,
                settings=dict(color=theme,motif=motif,illustration=True,hidePersonal=False)))
        cls.layout=w.pages(cls.rows,cls.refs,KEY,STAMP)

    def invalid(self, mutator, pattern):
        rows=deepcopy(self.rows);refs=deepcopy(self.refs);mutator(rows,refs)
        with self.assertRaisesRegex(ValueError,pattern):w.pages(rows,refs,KEY,STAMP)

    def test_exact_published_case_plan_agrees_with_independent_layout_slots(self):
        cases=load('released_widget_cases_for_page_test',APP/'scripts/acceptance/cases_v2.py')
        planner=load('widget_supplement_for_page_test',RECIPE/'scripts/acceptance/motif_supplement.py')
        known,missing=w.expected_slots();actual_known={};actual_missing={}
        for device in w.DEVICES:
            _,groups,new=planner.plan_device(cases.manifest(device),device)
            for (kind,family,theme),choices in groups.items():
                for motif,ident in choices.items():
                    slot=device,family,kind,theme,motif
                    if ident in new:actual_missing[slot]=ident
                    else:actual_known[slot]=ident+'.png'
        self.assertEqual(known,actual_known);self.assertEqual(missing,actual_missing)
        self.assertEqual(len(known),498);self.assertEqual(len(missing),3044)

    def test_all_28_pages_and_complete_ordered_slots_with_only_new_images(self):
        pages,all_shapes,images,media,objects=self.layout
        self.assertEqual(len(pages),28);self.assertEqual(len(images),3044);self.assertEqual(len(media),3044)
        self.assertEqual([p['index'] for p in pages],list(range(1,29)))
        self.assertEqual([(p['profile'],p['section']) for p in pages],[(d,k) for d in w.DEVICES for k in w.KINDS])
        self.assertEqual(sum(p['baseReferenceCount'] for p in pages),498)
        self.assertEqual(Counter(r['profile'] for r in images),w.NEW_COUNT)
        actual={(r['profile'],r['path'],r['sha256']) for r in images}
        self.assertEqual(actual,{(r['profile'],r['path'],r['sha256']) for r in self.rows})
        by_image={r['imageId'] for r in images};painted=set()
        for page in pages:
            pg=page['id'];device=page['profile'];kind=page['section'];shapes=all_shapes[pg]
            verify_shapes(shapes,pg)
            new_count=0;ref_count=0
            for family in w.FAMILIES[device]:
                band=uid(KEY,pg,PAGE_ROOT,'family-'+family)
                expected_tile_ids=[]
                for theme in w.THEMES:
                    for motif in w.MOTIFS:
                        slot=device,family,kind,theme,motif;tile=uid(KEY,pg,band,f'slot-{theme}-{motif}')
                        expected_tile_ids.append(tile)
                        children=[shapes[x] for x in shapes[tile]['shapes']]
                        raster=[r for r in children if any('fillImage' in f for f in r.get('fills',[]))]
                        if slot in self.refs:
                            ref_count+=1;self.assertEqual(raster,[])
                            values={r['name'] for r in children};ref=self.refs[slot]
                            self.assertTrue({'В базовом атласе',ref['path'],ref['pageId'],ref['imageId']}<=values)
                        else:
                            new_count+=1;self.assertEqual(len(raster),1);painted.add(raster[0]['id'])
                self.assertEqual([s for s in shapes[band]['shapes'] if s in expected_tile_ids],expected_tile_ids)
                # Independently check all 22 comparison cards are nonoverlapping.
                boxes=[shapes[s] for s in expected_tile_ids]
                for i,a in enumerate(boxes):
                    for b in boxes[:i]:
                        self.assertTrue(a['x']+a['width']<=b['x'] or b['x']+b['width']<=a['x'] or
                                        a['y']+a['height']<=b['y'] or b['y']+b['height']<=a['y'])
            self.assertEqual(new_count,page['sceneCount']);self.assertEqual(ref_count,page['baseReferenceCount'])
        self.assertEqual(painted,by_image)
        self.assertEqual(set(objects),{r['objectId'] for r in images})

    def test_all_originals_unchanged_aspect_locked_and_no_upscaling(self):
        pages,all_shapes,images,media,objects=self.layout
        originals={(r['profile'],r['path']):r for r in self.rows}
        for r in images:
            old=originals[r['profile'],r['path']];self.assertEqual(r['sha256'],digest(old['file']))
            shape=all_shapes[r['pageId']][r['imageId']];dim=(r['width'],r['height']);fill=shape['fills'][0]['fillImage']
            self.assertTrue(math.isclose(shape['width']/shape['height'],dim[0]/dim[1],rel_tol=1e-10))
            self.assertLessEqual(shape['width'],dim[0]);self.assertLessEqual(shape['height'],dim[1]);self.assertTrue(shape['proportionLock'])
            self.assertEqual((fill['width'],fill['height']),dim);self.assertTrue(fill['keepAspectRatio'])
            self.assertEqual(media[r['mediaId']]['mediaId'],r['objectId'])
            self.assertEqual((media[r['mediaId']]['width'],media[r['mediaId']]['height']),dim)
            self.assertEqual(objects[r['objectId']][1],r['sha256']);self.assertEqual(digest(objects[r['objectId']][0]),r['sha256'])
            self.assertNotIn('file',r)

    def test_stable_ids_and_order_do_not_depend_on_input_order(self):
        pages,shapes,images,media,objects=self.layout
        actual=w.pages(list(reversed(self.rows)),dict(reversed(list(self.refs.items()))),KEY,STAMP)
        self.assertEqual(actual[0],pages);self.assertEqual(actual[1],shapes);self.assertEqual(actual[2],images)
        self.assertEqual(actual[3],media);self.assertEqual(actual[4],objects)

    def test_missing_and_duplicate_slots_are_rejected(self):
        self.invalid(lambda rows,refs:rows.pop(),'Incomplete native/reference')
        self.invalid(lambda rows,refs:rows.__setitem__(-1,rows[0]),'duplicate or protected')
        self.invalid(lambda rows,refs:refs.pop(next(iter(refs))),'Incomplete native/reference')

    def test_misbound_reference_and_duplicate_original_identity_are_rejected(self):
        self.invalid(lambda rows,refs:refs[next(iter(refs))].update(path='wrong.png'),'Misbound original base')
        self.invalid(lambda rows,refs:refs[next(iter(refs))].update(imageId='invalid'),'Misbound original base')
        def duplicate(rows,refs):
            a,b=list(refs.values())[:2];b.update(pageId=a['pageId'],imageId=a['imageId'])
        self.invalid(duplicate,'Duplicate original base')

    def test_unprotected_expected_choices_only_and_no_new_base_copy(self):
        self.invalid(lambda rows,refs:rows[0].update(family='standby',locked=True),'duplicate or protected')
        self.invalid(lambda rows,refs:rows[0]['settings'].update(hidePersonal=True),'unauthorized supplemental')
        self.invalid(lambda rows,refs:rows[0].update(actualMotif='01'),'duplicate or protected')
        self.invalid(lambda rows,refs:rows[0].update(renderMode='accented'),'unauthorized supplemental')

    def test_changed_native_bytes_geometry_or_role_are_rejected(self):
        self.invalid(lambda rows,refs:rows[0].update(sha256='f'*64),'PNG changed')
        self.invalid(lambda rows,refs:rows[0].update(width=123),'Wrong widget PNG extent')
        self.invalid(lambda rows,refs:rows[0].update(path='wrong.png'),'unauthorized supplemental')
        self.invalid(lambda rows,refs:rows[0].update(renderer='mock'),'unauthorized supplemental')

    def test_russian_plural_for_real_format_counts(self):
        self.assertEqual(w.counted(4,'формат','формата','форматов'),'4 формата')
        self.assertEqual(w.counted(5,'формат','формата','форматов'),'5 форматов')
        self.assertEqual(w.counted(22,'вариант','варианта','вариантов'),'22 варианта')
        self.assertEqual(w.counted(111,'вариант','варианта','вариантов'),'111 вариантов')

if __name__=='__main__':unittest.main()
