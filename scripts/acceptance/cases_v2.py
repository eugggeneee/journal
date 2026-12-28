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
MOTIFS=tuple(f'{n:02d}' for n in range(1,11))+('solid',)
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
    ('1h01',439,'1:01','showcase'),('1h40',400,'1:40','showcase'),('2h00',380,'2:00','showcase'),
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
    sets={'original':base,'showcase':showcase,'lateClass':late,'firstSync':copy.deepcopy(showcase)}
    # Real counterfactual personal records, rather than relabelling a day
    # without classes as a widget without marks, tasks or attendance records.
    def personal_case(key, field, value):
        fixture=copy.deepcopy(showcase)
        personal=fixture['home']['personal']
        if value is None:personal.pop(field,None)
        else:personal[field]=value
        sets[key]=fixture
    def task_case(key, count, total, due_days=None, overdue=0, items=None):
        personal_case(key,'tasks',dict(count=count,totalCount=total,dueDays=due_days or {},overdue=overdue,later=0,items=items or []))
    task_case('tasksEmpty',0,0)
    task_case('tasksDone',0,2)
    task_case('tasksToday',1,1,{PRIVATE_DAY:1},items=[dict(text='Подготовить отчёт',due=PRIVATE_DAY)])
    task_case('tasksFuture',1,1,{'2026-12-24':1},items=[dict(text='Сдать работу',due='2026-12-24')])
    # Base verified example includes one overdue, one today, one tomorrow.
    sets['tasksOverdue']=copy.deepcopy(showcase)
    # A previous personal projection becomes overdue across local midnight.
    rolled=copy.deepcopy(showcase)
    rolled['home']['personal']['asOfDate']='2026-12-22'
    rolled['home']['personal']['tasks']=dict(count=2,totalCount=2,overdue=0,later=0,
        dueDays={'2026-12-22':1,PRIVATE_DAY:1},items=[dict(text='Подготовить отчёт',due='2026-12-22'),dict(text='Сдать работу',due=PRIVATE_DAY)])
    sets['tasksOverdueRollover']=rolled
    personal_case('gradesEmpty','grades',dict(count=0,latest=[]))
    personal_case('gradesRising','grades',dict(count=2,average=9.0,trend=1,
        latest=[dict(value=10,subject='Математика',date=PRIVATE_DAY),dict(value=8,subject='Математика',date='2026-12-22')]))
    personal_case('gradesBelowGoal','grades',dict(count=2,average=6.5,trend=-1,
        goals={'Математика':dict(target=8.0,average=6.5)},
        latest=[dict(value=5,subject='Математика',date=PRIVATE_DAY),dict(value=8,subject='Математика',date='2026-12-22')]))
    # Explicitly qualified absences: the limit counts only nonexcused hours.
    def absence_case(key,hours,latest,month='2026-12'):
        personal_case(key,'absences',dict(month=month,monthHours=hours,monthLimit=10,monthRemaining=max(0,10-hours),
            semesterHours=hours,semesterLimit=72,semesterRemaining=max(0,72-hours),
            semesterStart='2026-09-01',semesterEnd='2027-08-01',latest=latest))
    absence_case('absencesZero',0,[])
    absence_case('absencesExcused',0,[dict(date=PRIVATE_DAY,hours=2,excused=True,subject='Математика')])
    sets['absencesMixed']=copy.deepcopy(showcase)
    absence_case('absencesLimit',10,[dict(date=PRIVATE_DAY,hours=2,excused=False,subject='Математика')]+[
        dict(date=f'2026-12-{n:02}',hours=2,excused=False,subject='Информатика') for n in (22,21,20,19)])
    absence_case('absencesAboveLimit',12,[dict(date=PRIVATE_DAY,hours=2,excused=False,subject='Математика')]+[
        dict(date=f'2026-12-{n:02}',hours=2,excused=False,subject='Информатика') for n in (22,21,20,19,18)])
    absence_case('absencesOldMonth',2,[dict(date='2026-11-30',hours=2,excused=False,subject='Математика')],month='2026-11')
    for board in ('grades','tasks','absences'):
        personal_case(board+'MissingChild',board,None)
    denied=copy.deepcopy(showcase)
    denied['home']['personalAllowed']=False
    denied['home'].pop('personal',None)
    sets['personalDenied']=denied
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
    # Four-row geometry uses a real seven-lesson counterfactual with concise
    # subject labels; the original >80-character stress fixtures remain in
    # every old test. No duplicate or placeholder lesson is introduced.
    seven=copy.deepcopy(sets['n7'])
    for slot,title in zip(seven['home']['days'][PRIVATE_DAY]['slots'],
                          ('Информатика','Математика','История','Экономика','Правоведение','Английский','Практика')):
        slot['entries'][0]['subject']=title
    sets['showcaseSeven']=seven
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
                allcases.append(row(f'{k}-{fam}-{theme}',k,fam,'showcase',theme=theme,opts={'color':theme}))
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
        if not ios:
            # Android hosts can use every declared family at both larger text
            # sizes. Preserve the existing 2x1 cases and the long fixture.
            for family in ANDROID:
                if family=='2x1':continue
                for scale in ('large','maximum'):
                    allcases.append(row(f'{k}-{family}-text-{scale}',k,family,scale=scale))
    # All eleven choices are real native Home-widget renders of one
    # identical data story/size. Legacy/default/strict fallbacks are separate
    # counterfactuals whose pixel identity is required by the verifier.
    motif_family='medium' if ios else '4x2'
    for motif in MOTIFS:
        allcases.append(row(f'now-motif-{motif}','now',motif_family,'showcase',
                            opts={'motif':motif})|dict(expectedMotif=motif))
    for motif in MOTIFS:
        allcases.append(row(f'now-motif-light-{motif}','now',motif_family,'showcase',
                            theme='light',opts={'color':'light','motif':motif})|dict(expectedMotif=motif))
    # Every other native widget type exposes a configurable vector too.
    # Prove two alternatives plus the already captured default in BOTH themes.
    for kind in KINDS[1:]:
        for theme in ('light','dark'):
            for motif in ('02','solid'):
                allcases.append(row(f'{kind}-motif-{theme}-{motif}',kind,motif_family,'showcase',
                            theme=theme,opts={'color':theme,'motif':motif})|dict(expectedMotif=motif))
    for label,options,expected in (
        ('legacy-solid',{'illustration':False},'solid'),
        ('explicit-override',{'motif':'02','illustration':False},'02'),
        ('invalid-default',{'motif':'unknown'},'01'),
        ('hidden',{'motif':'10','hidePersonal':True},'solid'),
        ('hidden-solid',{'motif':'solid','hidePersonal':True},'solid'),
    ):
        allcases.append(row(f'now-motif-{label}','now',motif_family,'showcase',
                            opts=options)|dict(expectedMotif=expected))
    if ios:
        for label,motif in (('accented','10'),('accented-solid','solid')):
            allcases.append(row(f'now-motif-{label}','now',motif_family,'showcase',
                                opts={'motif':motif},mode='accented')|
                            dict(expectedMotif='solid',showsBackground=False,requiresTintBadge=True))
        schedule_families=('large','xlPortrait')+(('xlPad',) if device=='iPad' else ())
        now_families=('large','xlPortrait')+(('xlPad',) if device=='iPad' else ())
    else:
        schedule_families=('2x2','4x2','4x4','4x6','tablet')
        now_families=('4x4','4x6','tablet')
    for family in schedule_families:
        allcases.append(row(f'schedule-four-{family}','schedule',family,'showcaseSeven',minute=480)|
                        dict(expectedLessonRows=4))
    for family in now_families:
        allcases.append(row(f'now-capped-{family}','now',family,'showcaseSeven',minute=480)|
                        dict(expectedMinLessonRows=1,expectedMaxLessonRows=4))
    # Small widget families never trade their reading for a day progress rail.
    small=('small',) if ios else ('2x1','4x1','2x2','keyguard')
    for family in small:
        for kind in ('now','schedule'):
            allcases.append(row(f'{kind}-small-no-rail-{family}',kind,family,'showcaseSeven',minute=480)|
                            dict(expectedRail=False))
    if not ios:
        # Capture the same real hour strings already covered by the native
        # 54-check resize oracle. Every declared family (including protected
        # keyguard) has an explicit brand-digit image at normal and 200%.
        for family in ANDROID:
            for tag,minute,number,theme in (('1h40',620,'1:40','light'),('10h00',120,'10:00','dark')):
                for scale in ('normal','maximum'):
                    suffix='' if scale=='normal' else '-maximum'
                    allcases.append(row(f'now-{family}-timer-{tag}{suffix}','now',family,'lateClass',
                                        minute,theme,scale,opts={'color':theme})|
                                    dict(expectedReading=number,expectedUnit='ч:мин'))
    for cnt in range(8):
        for active in range(cnt+1):
            t=BELLS[active-1][0]+9 if active else 480
            allcases.append(row(f'now-daybar-{cnt}-{active}','now','medium' if ios else '4x2',f'n{cnt}',t))
    for phase,m in MINUTES:
        allcases.append(row(f'now-phase-{phase}','now','large' if ios else '4x4','n4',m))
    # Targeted shared semantic cases. Expected strings belong to the native
    # model of each device and never stand in for its actual rendered pixels.
    normal='medium' if ios else '4x2'
    def meaning(key,kind,fixture,apple,android=None,minute=900,opts=None,family=None):
        check=row(key,kind,family or normal,fixture,minute,opts=opts)
        check['expectedMeaning']=apple if ios or android is None else android
        if kind in ('tasks','absences') or key.startswith('now-statistics-'):
            check['expectedDeviceDate']=PRIVATE_DAY
        allcases.append(check)
    meaning('tasks-personal-empty','tasks','tasksEmpty',dict(title='Нет заданий',reading='0',hint='Добавьте первое задание',rowCount='0'),
        dict(title='Нет заданий',reading='0',hint='Добавьте первое задание',rowCount='0'))
    meaning('tasks-personal-all-done','tasks','tasksDone',dict(title='Всё сделано',reading='0',rowCount='0'),
        dict(title='Всё сделано',reading='0',hint='Нет открытых заданий',rowCount='0'))
    meaning('tasks-personal-today','tasks','tasksToday',dict(title='Срок сегодня',reading='1',hint='На сегодня: 1',rowCount='1'))
    meaning('tasks-personal-future','tasks','tasksFuture',dict(title='Ближайший срок',reading='1',hint='24 декабря',rowCount='1'))
    meaning('tasks-personal-overdue','tasks','tasksOverdue',dict(title='Срок прошёл',reading='3',hint='Просрочено: 1',rowCount='3'))
    meaning('tasks-personal-rollover','tasks','tasksOverdueRollover',dict(title='Срок прошёл',reading='2',hint='Просрочено: 1',rowCount='2'))
    meaning('grades-personal-empty','grades','gradesEmpty',dict(title='Нет отметок',reading='',hint='Добавьте первую отметку',rowCount='0'),
        dict(title='Нет отметок',reading='',hint='Добавьте первую отметку',rowCount='0'))
    meaning('grades-personal-okr','grades','showcase',
        dict(reading='≈7,50',row0='6 · ОКР | Деловые коммуникации'),
        dict(reading='7,50',row0='6 | Деловые коммуникации | ОКР'))
    meaning('grades-personal-rising','grades','gradesRising',dict(title='Средний балл',reading='≈9,00',eyebrow='Средний балл растёт'),
        dict(title='Средний балл',reading='9,00',eyebrow='Средний балл растёт'))
    meaning('grades-personal-below-goal','grades','gradesBelowGoal',dict(title='Средний балл',reading='≈6,50',eyebrow='Ниже цели по предмету'),
        dict(title='Средний балл',reading='6,50',eyebrow='Ниже цели по предмету'))
    meaning('absences-personal-zero','absences','absencesZero',dict(title='Без неуважительных пропусков',reading='0',eyebrow='Неуважительные пропуски'))
    meaning('absences-personal-excused','absences','absencesExcused',
        dict(title='Без неуважительных пропусков',reading='0',row0='2 ч · 23.12\nуваж. | Математика'),
        dict(title='Без неуважительных пропусков',reading='0',row0='2 ч\nуваж. | Математика | 23.12'))
    meaning('absences-personal-mixed','absences','absencesMixed',
        dict(reading='2',row0='2 ч · 23.12\nуваж. | Математика',row1='2 ч · 23.12\nнеуваж. | Деловые коммуникации'),
        dict(reading='2',row0='2 ч\nуваж. | Математика | 23.12',row1='2 ч\nнеуваж. | Деловые коммуникации | 23.12'))
    meaning('absences-personal-limit','absences','absencesLimit',dict(title='Лимит достигнут',reading='10'),
        dict(title='Лимит достигнут',reading='10'))
    meaning('absences-personal-above-limit','absences','absencesAboveLimit',dict(title='Лимит превышен',reading='12'))
    meaning('absences-personal-old-month','absences','absencesOldMonth',dict(title='Данные за прошлый месяц',reading='',rowCount='0'),
        dict(title='Данные за прошлый месяц',reading='',rowCount='0'))
    for board in ('tasks','grades','absences'):
        meaning(board+'-personal-missing-child',board,board+'MissingChild',dict(title='Нет данных',reading='',rowCount='0'))
        meaning(board+'-personal-denied',board,'personalDenied',dict(title='Данные скрыты',reading='',rowCount='0'),
            dict(title='Личные данные скрыты',reading='',rowCount='0'))
    for tag,minute in (('fresh',649),('stale',650)):
        meaning('actions-personal-cache-'+tag,'actions','showcase',
            dict(eyebrow='Идёт сейчас' if tag=='fresh' else 'По расписанию · Из кэша'),
            dict(eyebrow='Действия' if tag=='fresh' else 'По расписанию · Из кэша'),minute)
        meaning('week-personal-cache-'+tag,'week','showcase',
            dict(eyebrow='Неделя' if tag=='fresh' else 'Неделя · Из кэша',hint='По опубликованным дням'),minute=minute)
    for wanted in (True,False):
        meaning('now-statistics-'+('on' if wanted else 'off'),'now','showcase',dict(statsCount='3' if wanted else '0'),
            opts={'bottomStats':wanted},family='large' if ios else '4x4')
    # "Tomorrow after classes" must be exercised after the actual final bell
    # (18:30), not merely while class 1 is active. The next day is explicitly empty.
    # Both selected days in the frozen showcase were verified more than
    # twenty minutes before this timestamp. The native cache marker must
    # remain visible in the model alongside the *actual* selected day.
    tomorrow_eyebrow='Завтра · 24.12 · Из кэша'
    for wanted in (True,False):
        suffix='on' if wanted else 'off'
        meaning('schedule-tomorrow-'+suffix,'schedule','showcase',
            dict(title='Выходной',reading='',eyebrow=tomorrow_eyebrow) if wanted else dict(title='3 пары до 18:30',reading='3',eyebrow='Ср, 23 декабря · Из кэша'),
            dict(title='Занятий нет',reading='') if wanted else dict(title='Занятия на день',reading='3'),
            minute=1120,opts={'tomorrowAfter':wanted})
        meaning('now-tomorrow-'+suffix,'now','showcase',
            dict(title='Выходной',reading='',eyebrow=tomorrow_eyebrow) if wanted else dict(title='Пары закончились',reading='',eyebrow='Сейчас · Из кэша'),
            dict(title='Пары закончились',reading='',hint='Завтра: занятий нет' if wanted else 'Последняя пара до 18:30'),minute=1120,opts={'tomorrowAfter':wanted})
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
                if tag in ('60','1h01','1h40','10h00'):
                    large=row(f'now-{family}-timer-{tag}-maximum','now',family,case,minute,scale='maximum')
                    large['expectedReading']=number
                    allcases.append(large)
        # Use the same exact hour string as the Home countdown on every
        # remaining supported family, including system-owned inline text.
        # Compact accessories additionally exercise two-digit hours.
        for family in IOS:
            if family not in supported or family in ('small','medium'):continue
            for tag,minute,number,case in APPLE_TIMER_BOUNDARIES:
                if tag not in ('1h40','10h00'):continue
                for scale in ('normal','maximum'):
                    suffix='' if scale=='normal' else '-maximum'
                    check=row(f'now-{family}-timer-{tag}{suffix}','now',family,case,minute,scale=scale)
                    check['expectedReading']=number
                    allcases.append(check)
        # Freshness threshold of the real fixture, whose verifiedAt is 10:30
        # Minsk (minute 630). Both sides render the same actual date.
        for k in ('now','schedule'):
            for tag,minute,cached in (('fresh',649,False),('stale',650,True)):
                check=row(f'{k}-medium-cache-{tag}',k,'medium','showcase',minute)
                check['expectedCache']=cached
                allcases.append(check)
        # Full Home-family timing/scale variants; existing normal Large cases
        # are kept exactly once. Accessory inline/rect are intentionally checked too.
        for family in IOS:
            if family not in supported or family=='circle':continue
            for phase,minute in MINUTES:
                for scale in ('normal','maximum'):
                    if family=='large' and scale=='normal':continue
                    allcases.append(row(f'now-{family}-phase-{phase}-{scale}','now',family,'n4',minute,scale=scale))
        # WidgetKit's Home Screen clear/tinted appearance can remove the app
        # container while still using the authorized Home projection. Keep
        # background visibility separate from the protected-surface fixture.
        for k in KINDS:
            for family in IOS:
                if family not in supported or family in ('circle','rect','inline','standby'):continue
                for theme in ('light','dark'):
                    allcases.append(row(f'{k}-{family}-accented-bgless-{theme}',k,family,'showcase',theme=theme,mode='accented')|
                                    dict(showsBackground=False,requiresTintBadge=True))
                allcases.append(row(f'{k}-{family}-accented-maximum',k,family,scale='maximum',mode='accented')|
                                dict(showsBackground=False))
            # Custom appearance on a full-color host (e.g. iOS 18), and the
            # system's actual backgroundless accent mode with no shared data.
            for palette in ('tinted','clear'):
                allcases.append(row(f'{k}-small-explicit-{palette}',k,'small','showcase',opts={'color':palette},mode='full'))
            allcases.append(row(f'{k}-small-accented-first-sync',k,'small','firstSync',mode='accented')|
                            dict(showsBackground=False,snapshotAvailable=False,requiresTintBadge=True))
            # Feed real home data to the protected systemSmall surface as the
            # production provider does. The same lock snapshot with a changed
            # home twin must render exactly the same in StandBy/iPad Lock.
            family='standby' if device=='iPhone' else 'small'
            baseline=f'{k}-{family}-vibrant-private'
            for twin in (False,True):
                allcases.append(row(baseline+('-twin' if twin else ''),k,family,'privateTwin' if twin else 'showcase',mode='vibrant')|
                                dict(locked=True,showsBackground=False,requiresTintBadge=True,**({'privacyBaseline':baseline} if twin else {})))
            # Personal-data hiding remains effective even in accented Home.
            baseline=f'{k}-small-accented-hidden'
            for twin in (False,True):
                allcases.append(row(baseline+('-twin' if twin else ''),k,'small','privateTwin' if twin else 'showcase',
                                    opts={'hidePersonal':True},mode='accented')|
                                dict(showsBackground=False,requiresTintBadge=True,**({'privacyBaseline':baseline} if twin else {})))
        for c in allcases:
            c['requiresLayoutAudit']=c['family']!='inline'
    assert len({c['id'] for c in allcases})==len(allcases)
    if not ios:
        # These are assertions on the actual visible native text, not model
        # semantics (which can pass while a clipped label omits a real fact).
        for c in allcases:
            if c['case']=='original' and c['family'] in ('2x1','keyguard') and c['textScale'] in ('large','maximum'):
                if c['kind']=='now':c['rowsContain']=['35','мин','Из кэша']
                elif c['kind']=='week':c['rowsContain']=['3 пары','2/7','Из кэша']
        visible_facts={
            'schedule-tomorrow-on':['24 декабря','Из кэша','Занятий нет'],
            'grades-personal-okr':['6\nОКР','Деловые коммуникации'],
            'absences-personal-zero':['Месяц\n10 ч','Семестр\n72 ч','Остаток лимита'],
        }
        for c in allcases:
            if c['id'] in visible_facts:c['rowsContain']=visible_facts[c['id']]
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
