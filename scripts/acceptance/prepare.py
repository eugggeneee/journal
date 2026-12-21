"""Prepare isolated native widget probes for CI. Never used in release builds."""
import json
from pathlib import Path
import plistlib
import sys

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / 'widgets'))
from install import CARDS, CATALOG, shared_swift, widget_source
from art import resources

def samples():
    keys = 'day tomorrow now next first remaining countdown bell finish'.split()
    lines = {
        'tasks': ['Задания','3','На завтра: 2','Проект','Конспект','Чертёж'],
        'note':['Пометки','2','Практика','Семинар'],
        'recent':['Отметка','9','Литература'],
        'grades':['Средний балл','8,56','Отметок: 25'],
        'goal':['Математика','→ 9','Нужна одна десятка'],
        'limits':['Пропуски','4 ч','из 10 ч'],
        'calendar':['Пропуски','2 дня','Декабрь'],
        'add':['Задание','+','Добавить'],
        'addGrade':['Отметка','+','Добавить'],
        'deadline':['Сдать сегодня','2','На завтра: 3'],
        'overdue':['Просрочено','1','Проверьте задания'],
        'dueTomorrow':['Сдать завтра','3','17 декабря'],
        'now':['Физика','09:50','каб. 214'],
        'next':['Дальше · 10:10','305','Экономика'],
        'countdown':['До звонка','12','Пара № 1 · 09:50','Физика · 211','10:00 · Английский язык'],
        'bell':['До звонка','09:50','Пара № 1'],
        'finish':['Конец занятий','18:50','Осталось пар: 7'],
        'first':['Первая пара','08:20','Физика · 214'],
    }
    sets = {}
    for count in range(8):
        rows = [f'{8+i:02}:20 · {name} · {211+i}' for i,name in enumerate(
            ['Физика','Английский язык','Материаловедение','География','Физическая культура','Химия','История'][:count])]
        today = rows.copy()
        if today:
            today[0] = '▸ ' + today[0]
        cards = dict(lines)
        cards['day'] = ['Сегодня',str(count)] + (today or ['Пар нет'])
        cards['tomorrow'] = ['Завтра','08:20'] + rows
        cards['remaining'] = ['Осталось пар',str(count),f'Всего: {count}'] + today
        if count:
            cards['finish'] = ['Конец занятий',f'{8+count:02}:05',f'Осталось пар: {count}']
            if count==1:
                cards['next'] = ['Дальше','Последняя пара','Сегодня']
        if not count:
            for k in keys:
                if k != 'day':
                    cards[k] = [CARDS[k],'Пар нет','Завтра' if k=='tomorrow' else 'Сегодня']
        assert set(cards)==set(CARDS)
        sets[str(count)] = cards
    for state in ['Нет данных','Не опубликовано','Нет сети','Выберите группу','Дата не подтверждена','Нет звонков','Не обновилось']:
        sets[state] = {k:[CARDS[k],state,'Расписание'] for k in keys}
    for value in ("9", "10", "60", "1:01"):
        sets["type-timer-"+value.replace(":", "-")]={
            "countdown":["До звонка",value,"Пара № 1 · 10:00","Физика · 211","10:10 · Английский язык"]
        }
    for hour in ("09:59", "10:00"):
        sets["type-schedule-"+hour.replace(":", "-")]={
            "day":["Сегодня","2",f"▸ {hour} · Материаловедение · 211","10:10 · Английский язык · 212"]
        }
    sets["tinted"]=sets["7"]
    sets["cache"]={k:[v[0]+" · Из кэша"]+v[1:] for k,v in sets["7"].items() if k in keys}
    for active in range(7):
        rows=[r.removeprefix("▸ ") for r in sets["7"]["day"][2:]]
        rows[active]="▸ "+rows[active]
        sets["slot"+str(active+1)]={"day":["Сегодня · Изменения","7"]+rows}
    for phase in ["до обеда","до продолжения","до первой пары","до конца занятий"]:
        sets['phase'+str(len(sets))]={"countdown":[phase,"1:20","Пара № 2 · 12:20","Технология машиностроения · 307","12:40 · Информатика"]}
    for phase in ["Пары окончены","Пары отменены"]:
        sets['phase'+str(len(sets))]={"countdown":[phase,"18.12","Расписание"]}
    for status in ["offline","updated","unchanged","loading"]:
        sets[status]={"day":sets["7"]["day"]}
    sets["0"]["tasks"]=["Задания","0","Нет заданий"]
    sets["7"]["tasks"]=["Задания","3","Сегодня: 1","18.12  Материаловедение","19.12  Конспект","19.12  Чертёж"]
    sets={name:{k:v for k,v in cards.items() if k in CATALOG} for name,cards in sets.items()}
    return json.dumps(sets, ensure_ascii=False)

def apple():
    bundle=Path('Probe.app')
    resources(bundle,CARDS)
    (bundle/'cases.json').write_text(samples())
    (bundle/'Info.plist').write_bytes(plistlib.dumps(dict(
        CFBundleExecutable='Probe', CFBundleName='Probe', CFBundlePackageType='APPL',
        CFBundleIdentifier='org.journalqa.cards', CFBundleVersion='1',
        CFBundleShortVersionString='1.0', MinimumOSVersion='17.0', UIDeviceFamily=[1,2],
        UILaunchScreen={}, UIAppFonts=['JournalTimerDigits-Regular.ttf', 'RobotoFlex.ttf'])))
    src=widget_source(shared_swift()).split('private struct CardWidget')[0]
    # WidgetFamily is supplied by the system and read-only outside WidgetKit.
    old=r'@Environment(\.widgetFamily) private var family'
    assert old in src
    src=src.replace(old,'let family: WidgetFamily')
    src=src.replace(r'@Environment(\.widgetRenderingMode) private var rendering','let rendering: WidgetRenderingMode')
    # Outside WidgetKit no host supplies the container background.
    src=src.replace('.containerBackground(for: .widget) {','.background {')
    Path('Probe.swift').write_text(src+'\n'+(here/'Probe.swift').read_text())

def android(pin=False):
    root=Path('android/app/src')
    manifest=root/'debug/AndroidManifest.xml'
    xml=manifest.read_text()
    assert '</application>' not in xml
    manifest.write_text(xml.replace('</manifest>', '''<application>
        <activity android:name=".Probe" android:exported="true"/>
    </application></manifest>'''))
    if pin:
        manifest.write_text(manifest.read_text().replace(".Probe",".Pin"))
        dest=root/"debug/kotlin/eugggeneee/journal"
        dest.mkdir(parents=True,exist_ok=True)
        (dest/"Pin.kt").write_text((here/"Pin.kt").read_text())
        return
    assets=root/'debug/assets'
    assets.mkdir(exist_ok=True)
    (assets/'cases.json').write_text(samples())
    dest=root/'debug/kotlin/eugggeneee/journal'
    dest.mkdir(parents=True,exist_ok=True)
    (dest/'Probe.kt').write_text((here/'Probe.kt').read_text())
    src=next((root/'main/kotlin').rglob('Widgets.kt'))
    current=src.read_text().replace('private class Panel(', 'internal class Panel(')
    # Debug counters run inside the same serial refresh as the real renderer.
    current=current.replace('val ticks = linkedMapOf', 'var hits=0; var misses=0; val ticks = linkedMapOf')
    current=current.replace('val copy = RemoteViews(template)', 'hits++; val copy = RemoteViews(template)')
    current=current.replace('val day = panel(primary)', 'if(cacheable) misses++; val day = panel(primary)')
    current=current.replace('if (onlyDay != null) return //', 'if(minuteOnly) java.io.File(c.filesDir,"renders.txt").writeText("$hits $misses")\n        if (onlyDay != null) return //')
    legacy=Path('baseline/scripts/widgets/Widgets.kt').read_text()
    panel=legacy.split('    private class Panel(',1)[1].split('\n}',1)[0]
    start=current.index('    internal class Panel(')
    # The beta.17 panel kept the asset typeface on its surrounding Widgets object.
    # Give the copied control renderer a private cache, independent from current fonts.
    legacy_cache='    private var digits: Typeface? = null\n'
    src.write_text(current[:start]+legacy_cache+'    internal class LegacyPanel('+panel+'\n'+current[start:])

if __name__=='__main__':
    {'apple':apple,'android':android,'pin':lambda:android(True)}[sys.argv[1]]()
