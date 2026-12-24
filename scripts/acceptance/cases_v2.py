"""Inputs for native v2 probes. Base snapshots come from a real Dart projection.
All counterfactual variants are labeled fixtures, never represented as screenshots
of a student's installation or of a phone's actual launcher."""
from __future__ import annotations
import copy
from datetime import datetime, timedelta, timezone
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
KINDS = ('now','schedule','tasks','grades','absences','week','actions')
IOS = {'small':(158,158),'medium':(338,158),'large':(338,354),'xlPortrait':(338,550),'xlPad':(715,338),'standby':(338,338),
       'circle':(76,76),'rect':(172,76),'inline':(260,30)}
ANDROID = {'2x1':(180,96),'2x2':(180,180),'4x1':(360,96),'4x2':(360,180),
           '4x4':(360,380),'4x6':(360,560),'tablet':(720,340),'keyguard':(180,96)}
DEFAULT={'color':'dark','illustration':True,'rooms':True,'showTimes':True,'bottomStats':True,
         'hidePersonal':False,'countBreaks':True,'tomorrowAfter':True}
PRIVATE_DAY='2026-12-23'
MINUTES=(('before',480),('lesson',529),('inset',549),('gap',605),('lunch',724),('after',951))
BELLS=[(500,595),(615,710),(740,835),(850,945),(955,1020),(1030,1090),(1100,1160)]
MS=60_000
# Apple-only typography boundaries. Real timeline projections are still rendered
# by production SwiftUI: these are independent expectations, not drawn digits.
APPLE_TIMER_BOUNDARIES=(
    ('1',544,'1','showcase'),('2',543,'2','showcase'),
    ('3',542,'3','showcase'),('9',536,'9','showcase'),
    ('10',535,'10','showcase'),('35',510,'35','showcase'),
    ('59',441,'59','showcase'),('60',440,'60','showcase'),
    ('1h01',439,'1:01','showcase'),('2h00',380,'2:00','showcase'),
    ('10h00',120,'10:00','lateClass'))
def load_variants():
    p=ROOT/'test/fixtures/widgets/v2'
    base={k:json.loads((p/(k+'.json')).read_text()) for k in ('home','lock')}
    # Size comparison uses one legible, explicitly synthetic classroom story on both
    # platforms. It never replaces the exact full-length source used by stress tests.
    showcase=copy.deepcopy(base)
    home=showcase['home']; personalized=home['personal']
    home['days'][PRIVATE_DAY]['slots'][0]['entries'][0]['subject']='Информатика'
    for mark,subject in zip(personalized['grades']['latest'],('Деловые коммуникации','Математика','Информатика')):
        mark['subject']=subject
    for absence,subject in zip(personalized['absences']['latest'],('Математика','Деловые коммуникации')):
        absence['subject']=subject
    # A legitimate late-start fixture exercises two-digit hours. Ordinary
    # lesson times and existing fixtures are untouched.
    late=copy.deepcopy(showcase)
    for projection in late.values():
        day=projection['days'][PRIVATE_DAY]
        slot=day['slots'][0]
        slot.update(startMs=day['startMs']+720*MS,endMs=day['startMs']+815*MS,
                    breakStartMs=day['startMs']+765*MS,breakEndMs=day['startMs']+775*MS)
        slot.pop('changed',None);day.pop('changes',None)
        day['slots']=[slot]
    sets={'original':base,'showcase':showcase,'lateClass':late}
    for st in ('noGroup','empty','notPublished','offline','error','unknown'):
        f=copy.deepcopy(base)
        for t in f.values():
            for d in t['days'].values():
                d.update(status=st,slots=[],timingValid=False);d.pop('changes',None)
            if st=='noGroup':
                t['personalAllowed']=t['roomsAllowed']=False
                t.pop('personal',None)
        sets[st]=f
    for cnt in range(8):
        f=copy.deepcopy(base)
        for att,t in f.items():
            d=t['days'][PRIVATE_DAY];d.pop('changes',None);d.update(status='scheduled' if cnt else 'empty',timingValid=bool(cnt),slots=[])
            for j,(a,b) in enumerate(BELLS[:cnt]):
                node=dict(number=j+1,startMs=d['startMs']+a*MS,endMs=d['startMs']+b*MS)
                if j==0: node.update(breakStartMs=d['startMs']+545*MS,breakEndMs=d['startMs']+555*MS,lunchInside=False)
                if j==1: node['lunchAfter']=True
                if j>0: node['gapBefore']='lunch' if j==2 else 'break'
                if att=='home':
                    node['entries']=[{'subject':base['home']['days'][PRIVATE_DAY]['slots'][0]['entries'][0]['subject'] if j==0 else f'Учебный предмет {j+1}', 'room':f'Б-{401+j}'}]
                d['slots'].append(node)
        sets[f'n{cnt}']=f
    # Same lock document; change only home-private details. The OS-rendered outputs for
    # locked, concealed and StandBy surfaces must remain byte-identical.
    twin=copy.deepcopy(base)
    home=twin['home']
    for d in home['days'].values():
        for slot in d['slots']:
            for entry in slot.get('entries',[]):
                entry.update(subject='СЕКРЕТНАЯ_ЗАПИСЬ_A19',room='Кабинет Б-999')
    personal=home.get('personal') or {}
    for task in personal.get('tasks',{}).get('items',[]):task['text']='ЗАДАНИЕ_ЛИЧНОЕ_B62'
    for mark in personal.get('grades',{}).get('latest',[]):mark['subject']='СЕКРЕТНАЯ_ЗАПИСЬ_A19'
    if 'grades' in personal:personal['grades']['average']=1.25
    if 'absences' in personal:personal['absences']['monthHours']=43
    sets['privateTwin']=twin
    return sets
def manifest(device):
    ios=device in ('iPhone','iPad')
    families=IOS if ios else ANDROID
    if not ios and device not in ('pixel_6','pixel_tablet'):raise ValueError(device)
    def row(id,kind,family,case='original',minute=510,theme='dark',scale='normal',opts=None,mode=None):
        w,h=families[family]
        o=DEFAULT|dict(opts or {})
        return dict(id=id,kind=kind,family=family,case=case,minute=minute,width=w,height=h,theme=theme,
          textScale=scale,options=o,mode=mode or ('vibrant' if family in ('circle','rect','inline') else 'full'),
          locked=family in ('circle','rect','inline','keyguard','standby'))
    allcases=[]
    # Distinct homes / genuine accessory families; Android keyguard is a host category, not an iOS family.
    for k in KINDS:
        for fam in families:
            if fam=='xlPad' and device!='iPad':continue
            if fam=='standby' and device!='iPhone':continue
            for theme in ('light','dark'):
                allcases.append(row(f'{k}-{fam}-{theme}',k,fam,'showcase',theme=theme))
            if fam in ('circle','rect','inline','standby','keyguard'):
                allcases.append(row(f'{k}-{fam}-privacyTwin',k,fam,'privateTwin'))
        normal='medium' if ios else '4x2'
        for s in ('empty','notPublished','offline','noGroup','error','unknown'):
            allcases.append(row(f'{k}-reason-{s}',k,normal,s))
        for setting,b in DEFAULT.items():
            if setting!='color':allcases.append(row(f'{k}-option-{setting}',k,normal,opts={setting:not b}))
        for palette in (('light','amoled','graphite','teal','rose','purple','tinted','clear') if ios else ('light','amoled','graphite','teal','rose','purple','materialYou')):
            allcases.append(row(f'{k}-palette-{palette}',k,normal,opts={'color':palette},mode='accented' if palette in ('tinted','clear') else 'full'))
        for scale in ('large','maximum'):
            allcases.append(row(f'{k}-text-{scale}',k,'small' if ios else '2x1',scale=scale))
    for cnt in range(8):
        for active in range(cnt+1):
            t=BELLS[active-1][0]+9 if active else 480
            allcases.append(row(f'now-daybar-{cnt}-{active}','now','medium' if ios else '4x2',f'n{cnt}',t))
    for phase,m in MINUTES:
        allcases.append(row(f'now-phase-{phase}','now','large' if ios else '4x4','n4',m))
    if ios:
        # Keep the original plans intact. Actual per-family accessibility
        # rendering must not be inferred from just systemSmall.
        supported={c['family'] for c in allcases}
        for k in KINDS:
            for fam in IOS:
                if fam not in supported or fam=='small':continue
                allcases.append(row(f'{k}-{fam}-text-maximum',k,fam,scale='maximum'))
            # Same genuine long content at normal type size. Do not silently
            # replace the source title with the shorter gallery fixture.
            allcases.append(row(f'{k}-medium-long-copy',k,'medium'))
        for family in ('small','medium'):
            for tag,minute,number,case in APPLE_TIMER_BOUNDARIES:
                check=row(f'now-{family}-timer-{tag}','now',family,case,minute)
                check['expectedReading']=number
                allcases.append(check)
                if tag in ('60','1h01','10h00'):
                    large=row(f'now-{family}-timer-{tag}-maximum','now',family,case,minute,scale='maximum')
                    large['expectedReading']=number
                    allcases.append(large)
        # Freshness threshold of the real fixture, whose verifiedAt is 10:30
        # Minsk (minute 630). Both sides render the same actual date.
        for k in ('now','schedule'):
            for tag,minute,cached in (('fresh',649,False),('stale',650,True)):
                check=row(f'{k}-medium-cache-{tag}',k,'medium','showcase',minute)
                check['expectedCache']=cached
                allcases.append(check)
    assert len({c['id'] for c in allcases})==len(allcases)
    return allcases
def bundle():
    sets=load_variants()
    gold=json.loads((ROOT/'test/fixtures/widgets/v2/day-rail-geometry.json').read_text())
    days={};checks=[]
    for c in gold['cases']:
        key='-'.join(map(str,c['slots'])) or 'empty'
        if key not in days:
            day=copy.deepcopy(sets['n7']['lock']['days'][PRIVATE_DAY])
            day['slots']=[x for x in day['slots'] if x['number'] in c['slots']]
            for left,right in zip(day['slots'],day['slots'][1:]):
                if right['number']>left['number']+1:right['gapBefore']='window'
            if not day['slots']:day.update(status='empty',timingValid=False)
            days[key]=day
        checks.append(dict(id=c['id'],width=c['width'],minute=c['minute'],signature=key,
                           parts=[dict(id=k,x=x,w=w,selected=b) for k,x,w,b in c['parts']]))
    return dict(schema=2,studyDate=PRIVATE_DAY,sets=sets,railDays=days,railCases=checks,
                plans={d:manifest(d) for d in ('iPhone','iPad','pixel_6','pixel_tablet')})
