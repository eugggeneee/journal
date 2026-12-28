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
    def test_tinted_home_and_protected_native_paths_are_distinct(self):
        for profile in ('iPhone','iPad'):
            plan=cases_v2.manifest(profile)
            home={f for f in cases_v2.IOS if f not in ('standby','circle','rect','inline')}
            if profile=='iPhone':home.remove('xlPad')
            accented=[c for c in plan if '-accented-bgless-' in c['id']]
            self.assertEqual({(c['kind'],c['family'],c['theme']) for c in accented},
                             {(k,f,t) for k in cases_v2.KINDS for f in home for t in ('light','dark')})
            self.assertTrue(all(c['mode']=='accented' and not c['locked'] and not c['showsBackground']
                                and c['requiresTintBadge'] and not c['options']['hidePersonal'] for c in accented))
            first=[c for c in plan if c['id'].endswith('-accented-first-sync')]
            self.assertEqual({c['kind'] for c in first},set(cases_v2.KINDS))
            self.assertTrue(all(c['mode']=='accented' and c['requiresTintBadge'] and not c['snapshotAvailable'] for c in first))
            explicit=[c for c in plan if '-small-explicit-' in c['id']]
            self.assertEqual({(c['kind'],c['options']['color']) for c in explicit},
                             {(k,p) for k in cases_v2.KINDS for p in ('tinted','clear')})
            self.assertTrue(all(c['mode']=='full' for c in explicit))
            protected=[c for c in plan if c['id'].endswith('-vibrant-private')]
            self.assertEqual({c['kind'] for c in protected},set(cases_v2.KINDS))
            self.assertTrue(all(c['mode']=='vibrant' and c['locked'] and not c['showsBackground'] for c in protected))
            twins=[c for c in plan if 'privacyBaseline' in c]
            self.assertEqual(len(twins),2*len(cases_v2.KINDS))
            for twin in twins:
                baseline=next(c for c in plan if c['id']==twin['privacyBaseline'])
                self.assertEqual(twin['case'],'privateTwin')
                self.assertEqual(baseline['case'],'showcase')
                self.assertEqual((baseline['kind'],baseline['mode'],baseline['locked'],baseline['options']),
                                 (twin['kind'],twin['mode'],twin['locked'],twin['options']))
                self.assertTrue(twin['locked'] or twin['options']['hidePersonal'])
                self.assertFalse(twin['showsBackground'])
            maximum=[c for c in plan if c['id'].endswith('-accented-maximum')]
            self.assertEqual({(c['kind'],c['family']) for c in maximum},
                             {(k,f) for k in cases_v2.KINDS for f in home})
            self.assertTrue(all(c['textScale']=='maximum' and c['mode']=='accented' for c in maximum))

    def test_alpha_mask_guard_rejects_flattened_solid_or_missing_glyph(self):
        # These synthetic raster samples test only the verifier itself.
        # The release proof independently uses the actual native PNG.
        for family,pad,size in [('small',12,27),('medium',15,32),('standby',12,27)]:
            case={'id':'alpha-fixture','family':family}
            x=y=pad*2;diameter=size*2;center=x+diameter//2
            mask=(x+2,y+2,x+diameter-3,y+diameter-3)
            def image(): return Image.new('RGBA',(320,320))
            good=image();draw=ImageDraw.Draw(good)
            draw.ellipse(mask,outline=(255,255,255,150),width=2)
            draw.rectangle((center-3,center-10,center+3,center+10),fill='white')
            proof=verify.tinted_badge_proof(good,case)
            self.assertGreater(proof['transparentInterior'],.4)
            self.assertGreater(proof['opaqueGlyph'],.015)
            solid=image();ImageDraw.Draw(solid).ellipse(mask,fill='white')
            contour=image();ImageDraw.Draw(contour).ellipse(mask,outline=(255,255,255,150),width=2)
            glyph=image();ImageDraw.Draw(glyph).rectangle((center-3,center-10,center+3,center+10),fill='white')
            for bad in (solid,contour,glyph,image()):
                with self.assertRaisesRegex(ValueError,'flattened or empty native tint badge'):
                    verify.tinted_badge_proof(bad,case)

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
    def test_all_supported_android_families_have_two_real_font_sizes(self):
        for profile in ('pixel_6','pixel_tablet'):
            with self.subTest(profile=profile):
                plan=cases_v2.manifest(profile)
                matrix=[c for c in plan if c['id'].endswith(('text-large','text-maximum'))]
                expected={(k,f,s) for k in cases_v2.KINDS for f in cases_v2.ANDROID
                          for s in ('large','maximum')}
                self.assertEqual(len(matrix),len(expected))
                self.assertEqual({(c['kind'],c['family'],c['textScale']) for c in matrix},expected)
                for c in matrix:
                    k,f,t=(c['kind'],c['family'],c['textScale'])
                    ident=f'{k}-text-{t}' if f=='2x1' else f'{k}-{f}-text-{t}'
                    self.assertEqual(c['id'],ident)
                    self.assertEqual((c['width'],c['height']),cases_v2.ANDROID[f])
                    self.assertEqual(c['options'],cases_v2.DEFAULT)
                    self.assertEqual(c['locked'],f=='keyguard')
                    self.assertEqual(c['case'],'original')
                    self.assertEqual(c['theme'],'dark')
                self.assertEqual(sum('expectedMeaning' in c for c in plan),32)
    def test_apple_countdown_and_cache_boundaries_are_truthful(self):
        sets=cases_v2.load_variants()
        for profile in ('iPhone','iPad'):
            plan=cases_v2.manifest(profile)
            ordinary=[c for c in plan if 'expectedReading' in c and c['textScale']=='normal']
            supported=set(cases_v2.IOS)-({'xlPad'} if profile=='iPhone' else {'standby'})
            other={(f,v) for f in supported-{'small','medium'} for v in ('1:40','10:00')}
            self.assertEqual({(c['family'],c['expectedReading']) for c in ordinary},
                             {(f,v) for f in ('small','medium') for v in ('1','2','3','9','10','35','59','60','1:01','1:40','2:00','10:00')}|other)
            self.assertEqual(len(ordinary),36)
            self.assertEqual({(c['family'],c['expectedReading']) for c in plan
                               if 'expectedReading' in c and c['textScale']=='maximum'},
                             {(f,v) for f in ('small','medium') for v in ('60','1:01','1:40','10:00')}|other)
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
            self.assertEqual(len(cases_v2.manifest(profile)),544)
            plan=cases_v2.manifest(profile)
            self.assertFalse(any('expectedCache' in c for c in plan))
            hours=[c for c in plan if 'expectedReading' in c]
            self.assertEqual(len(hours),32)
            self.assertEqual({(c['family'],c['expectedReading'],c['textScale']) for c in hours},
                             {(f,v,s) for f in cases_v2.ANDROID for v in ('1:40','10:00') for s in ('normal','maximum')})
            for c in hours:
                self.assertEqual((c['case'],c['expectedUnit']),('lateClass','ч:мин'))
                slot=sets['lateClass']['lock']['days'][cases_v2.PRIVATE_DAY]['slots'][0]
                midnight=sets['lateClass']['lock']['days'][cases_v2.PRIVATE_DAY]['startMs']
                delta=(slot['startMs']-midnight)//cases_v2.MS-c['minute']
                self.assertEqual(c['expectedReading'],'%d:%02d'%divmod(delta,60))
    def test_semantic_fixtures_are_distinct_real_personal_states(self):
        sets=cases_v2.load_variants()
        table={k:v['home']['personal'] for k,v in sets.items() if k.startswith(('tasks','grades','absences'))}
        self.assertEqual(table['tasksEmpty']['tasks']['totalCount'],0)
        self.assertEqual(table['tasksDone']['tasks']['totalCount'],2)
        self.assertEqual(table['tasksDone']['tasks']['count'],0)
        self.assertEqual(table['tasksToday']['tasks']['dueDays'],{cases_v2.PRIVATE_DAY:1})
        self.assertEqual(table['tasksOverdue']['tasks']['overdue'],1)
        self.assertEqual(table['tasksOverdueRollover']['tasks']['overdue'],0)
        self.assertEqual(table['tasksOverdueRollover']['asOfDate'],'2026-12-22')
        self.assertNotIn('average',table['gradesEmpty']['grades'])
        for key in ('gradesRising','gradesBelowGoal'):
            g=table[key]['grades']
            self.assertEqual(g['average'],sum(q['value'] for q in g['latest'])/len(g['latest']))
        for key in ('absencesZero','absencesExcused','absencesMixed','absencesLimit','absencesAboveLimit','absencesOldMonth'):
            a=table[key]['absences']
            self.assertEqual(a['monthHours'],sum(r['hours'] for r in a['latest'] if not r['excused']))
        for board in ('tasks','grades','absences'):
            self.assertNotIn(board,table[board+'MissingChild'])
        self.assertFalse(sets['personalDenied']['home']['personalAllowed'])
        self.assertNotIn('personal',sets['personalDenied']['home'])
        for name,value in sets.items():
            if name in table or name=='personalDenied':
                self.assertEqual(value['lock'],sets['showcase']['lock'])
                self.assertNotIn('personal',value['lock'])
    def test_targeted_semantics_and_full_apple_phase_geometry(self):
        profiles=('iPhone','iPad','pixel_6','pixel_tablet')
        counts=[761,777,544,544]
        for dev,n in zip(profiles,counts):
            plan=cases_v2.manifest(dev)
            self.assertEqual(len(plan),n)
            semantic=[r for r in plan if 'expectedMeaning' in r]
            self.assertEqual(len(semantic),32)
            self.assertEqual({r['kind'] for r in semantic},set(cases_v2.KINDS))
            for r in semantic:
                self.assertTrue(r['expectedMeaning'])
                self.assertTrue(all(type(k) is str and type(v) is str for k,v in r['expectedMeaning'].items()))
                if r['kind'] in ('tasks','absences') or r['id'].startswith('now-statistics-'):
                    self.assertEqual((r['expectedDeviceDate'],r['minute']),(cases_v2.PRIVATE_DAY,900))
                if dev in ('iPhone','iPad'):
                    self.assertEqual(r['requiresLayoutAudit'],r['family']!='inline')
            if dev not in ('iPhone','iPad'):continue
            families=set(cases_v2.IOS)-({'xlPad'} if dev=='iPhone' else {'standby'})-{'circle'}
            for fam in families:
                for phase,minute in cases_v2.MINUTES:
                    for scale in ('normal','maximum'):
                        ident=f'now-{fam}-phase-{phase}-{scale}'
                        if fam=='large' and scale=='normal':ident='now-phase-'+phase
                        found=[r for r in plan if r['id']==ident]
                        self.assertEqual(len(found),1)
                        self.assertEqual((found[0]['minute'],found[0]['textScale'],found[0]['case']),(minute,scale,'n4'))
    def test_tomorrow_labels_exactly_identify_the_selected_cached_day(self):
        # Independent fixture facts: the final bell is past; the following
        # day is confirmed empty; both snapshots are stale at this instant.
        days=cases_v2.load_variants()['showcase']['home']['days']
        today,tomorrow=days['2026-12-23'],days['2026-12-24']
        now=today['startMs']+1120*cases_v2.MS
        self.assertEqual((today['status'],tomorrow['status']),('scheduled','empty'))
        self.assertGreaterEqual(now,max(slot['endMs'] for slot in today['slots']))
        for day in (today,tomorrow):
            self.assertGreaterEqual(now-day['verifiedAtMs'],1_200_000)
        exact={
            'now-tomorrow-on':dict(title='Выходной',reading='',eyebrow='Завтра · 24.12 · Из кэша'),
            'schedule-tomorrow-on':dict(title='Выходной',reading='',eyebrow='Завтра · 24.12 · Из кэша'),
            'now-tomorrow-off':dict(title='Пары закончились',reading='',eyebrow='Сейчас · Из кэша'),
            'schedule-tomorrow-off':dict(title='3 пары до 18:30',reading='3',eyebrow='Ср, 23 декабря · Из кэша')}
        for profile in ('iPhone','iPad'):
            plan={c['id']:c for c in cases_v2.manifest(profile)}
            for ident,expected in exact.items():
                with self.subTest(profile=profile,case=ident):
                    c=plan[ident]
                    self.assertEqual(c['expectedMeaning'],expected)
                    self.assertEqual(c['options']['tomorrowAfter'],ident.endswith('-on'))
                    self.assertEqual((c['case'],c['minute']),('showcase',1120))
                    self.assertEqual(verify.boundary_proof(c,{'actualMeaning':expected}),{'expectedMeaning':expected})
                    for wrong in (
                        {k:v for k,v in expected.items() if k!='eyebrow'},
                        expected|dict(eyebrow='Сейчас'),
                        expected|dict(eyebrow='Завтра · 23.12 · Из кэша'),
                        expected|dict(eyebrow='Завтра · 24.12')):
                        with self.assertRaisesRegex(ValueError,'wrong real native semantic copy'):
                            verify.boundary_proof(c,{'actualMeaning':wrong})
        # The Android production model has a deliberately different wording;
        # do not accidentally apply the Apple exact-string requirements.
        for profile in ('pixel_6','pixel_tablet'):
            plan={c['id']:c for c in cases_v2.manifest(profile)}
            self.assertEqual(plan['schedule-tomorrow-on']['expectedMeaning'],dict(title='Занятий нет',reading=''))
            self.assertEqual(plan['schedule-tomorrow-off']['expectedMeaning'],dict(title='Занятия на день',reading='3'))
            self.assertEqual(plan['now-tomorrow-on']['expectedMeaning'],
                dict(title='Пары закончились',reading='',hint='Завтра: занятий нет'))
            self.assertEqual(plan['now-tomorrow-off']['expectedMeaning'],
                dict(title='Пары закончились',reading='',hint='Последняя пара до 18:30'))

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
    def test_actual_visible_native_semantic_facts_are_mandatory(self):
        for profile in ('pixel_6','pixel_tablet'):
            cases={c['id']:c for c in cases_v2.manifest(profile)}
            self.assertEqual(len(cases),544)
            for family in ('','keyguard-'):
                for scale in ('large','maximum'):
                    self.assertEqual(cases[f'now-{family}text-{scale}']['rowsContain'],['35','мин','Из кэша'])
                    self.assertEqual(cases[f'week-{family}text-{scale}']['rowsContain'],['3 пары','2/7','Из кэша'])
            self.assertEqual(cases['grades-personal-okr']['rowsContain'][0],'6\nОКР')
            self.assertIn('Семестр\n72 ч',cases['absences-personal-zero']['rowsContain'])
            self.assertIn('24 декабря',cases['schedule-tomorrow-on']['rowsContain'])
        case={'id':'cache','rowsContain':['35 мин','Из кэша']}
        self.assertEqual(verify.boundary_proof(case,{'actualVisibleText':['35 мин','Из кэша']}),{'expectedVisibleText':['35 мин','Из кэша']})
        for row in ({},{'actualMeaning':{'eyebrow':'Из кэша'}},{'actualVisibleText':['35 мин до перемены…']}):
            with self.assertRaisesRegex(ValueError,'missing real visible native text'):
                verify.boundary_proof(case,row)
        case={'id':'okr','rowsContain':['6\nОКР']}
        self.assertEqual(verify.boundary_proof(case,{'actualVisibleText':['6\nОКР','Деловые коммуникации']}),{'expectedVisibleText':['6\nОКР']})

    def test_motif_and_lesson_matrix_enumerates_actual_native_acceptance_cases(self):
        for profile in ('iPhone','iPad','pixel_6','pixel_tablet'):
            apple=profile in ('iPhone','iPad');cases={c['id']:c for c in cases_v2.manifest(profile)}
            for motif in cases_v2.MOTIFS:
                c=cases['now-motif-'+motif];self.assertEqual(c['expectedMotif'],motif)
                self.assertEqual(c['options']['motif'],motif)
                self.assertEqual((c['case'],c['minute']),('showcase',510))
                light=cases['now-motif-light-'+motif]
                self.assertEqual((light['expectedMotif'],light['theme'],light['options']['color']),(motif,'light','light'))
            for kind in cases_v2.KINDS[1:]:
                for theme in ('light','dark'):
                    for motif in ('02','solid'):
                        c=cases[f'{kind}-motif-{theme}-{motif}']
                        self.assertEqual((c['kind'],c['theme'],c['options']['color'],c['expectedMotif']),(kind,theme,theme,motif))
            for suffix,motif in (('legacy-solid','solid'),('explicit-override','02'),
                                 ('invalid-default','01'),('hidden','solid'),('hidden-solid','solid')):
                self.assertEqual(cases['now-motif-'+suffix]['expectedMotif'],motif)
            self.assertNotIn('motif',cases['now-motif-legacy-solid']['options'])
            self.assertFalse(cases['now-motif-legacy-solid']['options']['illustration'])
            self.assertFalse(cases['now-motif-explicit-override']['options']['illustration'])
            if apple:
                self.assertEqual(cases['now-motif-accented']['expectedMotif'],'solid')
                self.assertEqual(cases['now-motif-accented-solid']['expectedMotif'],'solid')
            expected_families=({'large','xlPortrait'}|({'xlPad'} if profile=='iPad' else set())
                               if apple else {'2x2','4x2','4x4','4x6','tablet'})
            self.assertEqual({c['family'] for c in cases.values() if 'expectedLessonRows' in c},expected_families)
            for family in expected_families:
                c=cases['schedule-four-'+family]
                self.assertEqual((c['expectedLessonRows'],c['case'],c['minute']),(4,'showcaseSeven',480))
            caps={c['family'] for c in cases.values() if 'expectedMaxLessonRows' in c}
            self.assertEqual(caps,expected_families if apple else {'4x4','4x6','tablet'})
            for family in caps:
                c=cases['now-capped-'+family]
                self.assertEqual((c['expectedMinLessonRows'],c['expectedMaxLessonRows'],c['case']),(1,4,'showcaseSeven'))
            small={'small'} if apple else {'2x1','4x1','2x2','keyguard'}
            self.assertEqual({(c['kind'],c['family']) for c in cases.values() if c.get('expectedRail') is False},
                             {(k,f) for k in ('now','schedule') for f in small})
        fixtures=cases_v2.load_variants()
        days={k:fixtures[k]['home']['days'][cases_v2.PRIVATE_DAY] for k in ('n7','showcaseSeven')}
        self.assertEqual(len(days['showcaseSeven']['slots']),7)
        self.assertEqual(len({s['entries'][0]['subject'] for s in days['showcaseSeven']['slots']}),7)
        self.assertGreater(len(days['n7']['slots'][0]['entries'][0]['subject']),80)
        for a,b in zip(days['n7']['slots'],days['showcaseSeven']['slots']):
            self.assertEqual({k:v for k,v in a.items() if k!='entries'},{k:v for k,v in b.items() if k!='entries'})
        self.assertEqual(fixtures['n7']['lock'],fixtures['showcaseSeven']['lock'])

    def test_motif_boundaries_and_pixel_controls_fail_closed(self):
        for case,passing,invalid in [
            ({'id':'motif','expectedMotif':'02'},{'actualMotif':'02'},({}, {'actualMotif':'01'}, {'actualMotif':2})),
            ({'id':'row','expectedLessonRows':4},{'actualLessonRows':4},({}, {'actualLessonRows':'4'}, {'actualLessonRows':5})),
            ({'id':'rail','expectedRail':False},{'actualRail':False},({}, {'actualRail':True}, {'actualRail':0})),
            ({'id':'cap','expectedMinLessonRows':1,'expectedMaxLessonRows':4},{'actualLessonRows':3},
              ({}, {'actualLessonRows':False}, {'actualLessonRows':0}, {'actualLessonRows':5}))]:
            self.assertTrue(verify.boundary_proof(case,passing))
            for row in invalid:
                with self.assertRaisesRegex(ValueError,'missing or wrong native'):
                    verify.boundary_proof(case,row)
        for apple in (True,False):
            prefix='now-motif-'
            pixels={prefix+m:m for m in cases_v2.MOTIFS}
            family='medium' if apple else '4x2'
            baseline='now-'+family+'-dark'
            pixels.update({prefix+'light-'+m:'light-'+m for m in cases_v2.MOTIFS})
            pixels['now-'+family+'-light']='light-01'
            for kind in cases_v2.KINDS[1:]:
                for theme in ('light','dark'):
                    for option in (None,'02','solid'):
                        key=f'{kind}-{family}-{theme}' if option is None else f'{kind}-motif-{theme}-{option}'
                        pixels[key]=key
            pixels.update({baseline:'01',prefix+'legacy-solid':'solid',prefix+'explicit-override':'02',
                           prefix+'invalid-default':'01',prefix+'hidden':'hidden',prefix+'hidden-solid':'hidden'})
            if apple:pixels.update({prefix+'accented':'accented',prefix+'accented-solid':'accented'})
            self.assertEqual(verify.motif_image_proof(pixels,apple),
                 dict(distinctChoicesPerTheme=11,otherKindThemeGroups=12,pixelIdenticalControls=7 if apple else 6))
            for k in pixels:
                missing=pixels.copy();del missing[k]
                with self.assertRaisesRegex(ValueError,'missing native motif raster'):
                    verify.motif_image_proof(missing,apple)
            for wrong in ({prefix+'09':'01'},{prefix+'hidden':'10'}, {baseline:'solid'},
                          {prefix+'legacy-solid':'01'},{prefix+'explicit-override':'solid'},
                          {prefix+'light-09':'light-01'},{'grades-motif-light-02':f'grades-{family}-light'}):
                with self.assertRaises(ValueError):verify.motif_image_proof(pixels|wrong,apple)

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
    def test_predecessor_receipt_requires_two_distinct_real_old_ids(self):
        from configure_check import require_baseline_receipt
        first={'id':17,'provider':'eugggeneee.journal.JournalCountdown'}
        second={'id':18,'provider':'eugggeneee.journal.JournalDay'}
        with tempfile.TemporaryDirectory() as temp:
            f=Path(temp)/'pins.json'
            f.write_text(json.dumps([first,second]))
            self.assertEqual(require_baseline_receipt(f),[first,second])
            for broken in ([first], [first,dict(second,id=17)], [first,dict(second,id=0)],
                           [first,dict(second,id=True)], [first,dict(second,provider='eugggeneee.journal.JournalV2Day')],
                           [first,dict(second,extra=1)], [first,second,second], {'pins':[first,second]}):
                f.write_text(json.dumps(broken))
                with self.assertRaises(ValueError):require_baseline_receipt(f)
            f.write_text('{')
            with self.assertRaises(ValueError):require_baseline_receipt(f)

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
    def test_new_native_receipts_reject_missing_or_partial_proofs(self):
        with tempfile.TemporaryDirectory() as t:
            d=Path(t)
            apple=d/'native-refresh.txt';android=d/'timer-typography.txt'
            apple.write_text('PASS 23 independent real V2 native store assertions: revision isolation, legacy upgrade, clock rollback, cache migration, privacy, coherent read, epoch revocation.')
            android.write_text('54 actual native timer typography checks')
            self.assertEqual(verify.apple_refresh_proof(d),23)
            self.assertEqual(verify.android_timer_typography_proof(d),54)
            apple.write_text('PASS 0 independent real V2 native store assertions: revision isolation, legacy upgrade, clock rollback, cache migration, privacy, coherent read, epoch revocation.')
            android.write_text('53 actual native timer typography checks')
            with self.assertRaises(ValueError):verify.apple_refresh_proof(d)
            with self.assertRaises(ValueError):verify.android_timer_typography_proof(d)
            apple.unlink();android.unlink()
            with self.assertRaises(FileNotFoundError):verify.apple_refresh_proof(d)
            with self.assertRaises(FileNotFoundError):verify.android_timer_typography_proof(d)
    def test_apple_tracking_boundary_receipt_requires_both_exact_native_markers(self):
        with tempfile.TemporaryDirectory() as t:
            d=Path(t);f=d/'activity-boundary.txt'
            first='PASS ActivityKit typed freshness: nil, future, 20-minute boundary, overflow'
            second='PASS ActivityKit exact boundary: 57 assertions including half-open segments, revision, rollback, stale and fail-closed data'
            f.write_text(first+'\n'+second+'\n')
            proof=verify.apple_activity_boundary_proof(d)
            self.assertEqual((proof['typedFreshnessAssertions'],proof['boundaryAssertions']),(9,57))
            for wrong in (first,second,first+'\n'+second.replace('57','43'),first+'\n'+second+'\nFAIL'):
                f.write_text(wrong+'\n')
                with self.assertRaises(ValueError):verify.apple_activity_boundary_proof(d)
            f.unlink()
            with self.assertRaises(FileNotFoundError):verify.apple_activity_boundary_proof(d)
    def test_live_tracking_actual_notification_or_distinct_platform_denial(self):
        with tempfile.TemporaryDirectory() as t:
            d=Path(t);f=d/'live-tracking.json';valid=dict(clockMs=100_000,checkAtMs=160_000,segmentEndMs=280_000,
                noAmbientStart=True,wrongEpochRejected=True,wrongSegmentRejected=True,anonymousTimer=True,eligibleShape=True,promotionPermission=True,
                posted=True,promoted=False,result='posted',stopped=True,freshExtension=True,oldStopRejected=True,bellRevoked=True,epochRevoked=True,
                sdkInt=36,buildId='BP4A.test',modernFieldsValid=True,manifestPromotionDeclared=True,
                ordinaryPermissionGranted=True,ordinaryNotificationsEnabled=True,channelImportance=2,
                promotionAllowedByManager=True,legacyColorizedControlAccepted=False,legacyControlUnposted=True,eligibilityReason='modernEligible')
            f.write_text(json.dumps(valid));self.assertTrue(verify.android_live_tracking_proof(d)['posted'])
            denied=valid|dict(result='platformUnavailable',posted=False,promotionPermission=False,
                promotionAllowedByManager=False,eligibilityReason='promotionDeniedBySystem')
            f.write_text(json.dumps(denied));self.assertFalse(verify.android_live_tracking_proof(d)['posted'])
            legacy=denied|dict(buildId='BE2A.test',eligibleShape=False,legacyColorizedControlAccepted=True,
                eligibilityReason='legacyFrameworkPolicy')
            f.write_text(json.dumps(legacy));self.assertFalse(verify.android_live_tracking_proof(d)['posted'])
            for bad in (valid|dict(posted=False),valid|dict(freshExtension=False),valid|dict(oldStopRejected=False),valid|dict(checkAtMs=280_000),
                        valid|dict(result='platformUnavailable',posted=False),denied|dict(promoted=True),
                        legacy|dict(legacyColorizedControlAccepted=False),legacy|dict(modernFieldsValid=False),
                        legacy|dict(legacyControlUnposted=False),denied|dict(promotionAllowedByManager=True),
                        denied|dict(manifestPromotionDeclared=False),denied|dict(ordinaryPermissionGranted=False),
                        denied|dict(ordinaryNotificationsEnabled=False),denied|dict(channelImportance=1),
                        denied|dict(eligibilityReason='legacyFrameworkPolicy'),legacy|dict(eligibilityReason='promotionDeniedBySystem')):
                f.write_text(json.dumps(bad))
                with self.assertRaises(ValueError):verify.android_live_tracking_proof(d)
            f.unlink()
            with self.assertRaises(FileNotFoundError):verify.android_live_tracking_proof(d)
    def test_android_sync_receipt_requires_failed_ack_repair_and_every_real_id(self):
        with tempfile.TemporaryDirectory() as t:
            d=Path(t);f=d/'native-sync.json';png=d/'native-sync-grade.png'
            img=Image.new('RGBA',(120,80),'navy');ImageDraw.Draw(img).rectangle((31,12,70,55),fill='white')
            img.save(png)
            valid=dict(registered=list(range(1,9)),attempted=list(range(1,9)),rejectedHost=3,
                initialAck=True,failedAck=False,durableAfterFailure=True,retryAck=True,
                expiredAck=False,isolatedInstances=True,isolatedMotifs=True,matchedVisibleAverage=True,shownAverage='9,25',width=120,height=80)
            f.write_text(json.dumps(valid))
            self.assertEqual(verify.android_sync_proof(d)['registeredInstances'],8)
            for key,wrong in [('attempted',list(range(1,8))),('registered',[1]*8),('rejectedHost',42),
                              ('initialAck',False),('failedAck',True),('durableAfterFailure',False),('retryAck',False),
                              ('expiredAck',True),('isolatedInstances',False),('isolatedMotifs',False),('matchedVisibleAverage',False),
                              ('shownAverage','7,50'),('width',121),('failedAck',0)]:
                with self.subTest(key=key,wrong=wrong):
                    f.write_text(json.dumps(valid|{key:wrong}))
                    with self.assertRaises(ValueError):verify.android_sync_proof(d)
            f.write_text(json.dumps(valid));Image.new('RGBA',(120,80),'white').save(png)
            with self.assertRaisesRegex(ValueError,'blank or malformed'):verify.android_sync_proof(d)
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
            # Synthetic receipt only tests the later wrong-renderer gate.
            (d/'done.txt').write_text('ok')
            fake=sample|dict(png=sample['id']+'.png',renderer='Penpot-export')
            (d/'rows.json').write_text(json.dumps([fake]))
            with patch.object(verify,'manifest',return_value=[sample]),self.assertRaisesRegex(ValueError,'wrong provenance'):
                verify.verify(d,'0'*40)
if __name__=='__main__':unittest.main()
