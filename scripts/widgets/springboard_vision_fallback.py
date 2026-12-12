"""Opt-in real Home placement after AX failure; never counts a preview as a placement."""
import json
import os
import signal
import subprocess
import time
from pathlib import Path
from capture_ios import DIMENSIONS, digest, png_size, sim

HOME_ICONS = {'camera','photos','calendar','clock','maps','settings','app store','notes','reminders',
              'weather','камера','фото','календарь','часы','карты','настройки','заметки','погода','напоминания'}
EDIT = ('Edit', 'Изменить')
HOME_EDIT = ('Edit Home Screen', 'Изменить экран «Домой»')
ADD = ('Add Widget', 'Добавить виджет')
DONE = ('Done', 'Готово')
SEARCH = ('Search Widgets', 'Поиск виджетов')
TIMER = ('До звонка',)
ACTIVE = ('До конца пары', 'До конца перерыва', 'До начала пары')
SMALL = ('Small', 'Small Widget', 'Малый', 'Маленький', 'Малый виджет', 'Маленький виджет')
OPEN_MODAL = ('Open in "Journal"?', 'Открыть в "Journal"?')
CANCEL = ('Cancel', 'Отмена')
OPEN = ('Open', 'Открыть')


class UnexpectedNativeDisplay(ValueError):
    pass


def folded(value):
    return ' '.join(str(value).strip().lower().translate(str.maketrans('“”«»', '""""')).split())


def find(data, labels, condition=lambda _row: True):
    names = {folded(label) for label in labels}
    matching = [row for row in data.get('text', [])
                if float(row.get('confidence', 0)) >= .62 and folded(row.get('text', '')) in names
                and condition(row)]
    if len(matching) > 1:
        raise UnexpectedNativeDisplay('Multiple controls: ' + '/'.join(labels))
    return matching[0] if matching else None


def home_icons(data):
    return sorted({folded(row.get('text','')) for row in data.get('text', [])
                   if float(row.get('confidence',0)) >= .65 and folded(row.get('text','')) in HOME_ICONS})


def small_geometry(data):
    return any(435 <= int(r['width']) <= 555 and 425 <= int(r['height']) <= 555
               and abs(int(r['width']) - int(r['height'])) <= 39 and int(r['points']) >= 1200
               for r in data.get('neutralTimerRegions', []))


def live_small(data):
    return (len(home_icons(data)) >= 2 and find(data,TIMER) is not None
            and find(data,ACTIVE) is not None and small_geometry(data)
            and find(data,(*ADD,*DONE)) is None)


def coordinate(row):
    x = float(row['x']) + float(row['width'])/2
    y = float(row['y']) + float(row['height'])/2
    if not (20 <= x < DIMENSIONS[0]-20 and 90 <= y < DIMENSIONS[1]-70):
        raise UnexpectedNativeDisplay('Detected control outside visible usable screen')
    return str(round(x/3)), str(round(y/3))


def safe_home_background(data):
    if len(home_icons(data)) < 2:
        raise UnexpectedNativeDisplay('Native Home icon evidence missing')
    rows = data.get('text', [])
    for y in (2090,2050,1980):
        for x in (600,324,876):
            if not any(r['x']-48 <= x <= r['x']+r['width']+48
                       and r['y']-165 <= y <= r['y']+r['height']+35 for r in rows):
                return str(round(x/3)), str(round(y/3))
    raise UnexpectedNativeDisplay('No safe visible Home Screen background')


class VisionCapture:
    def __init__(self, tool_probe, compiler_folder):
        self.shared = tool_probe
        prebuilt = os.environ.get('JOURNAL_SPRINGBOARD_VISION')
        if prebuilt:
            self.binary = Path(prebuilt)
            if not self.binary.is_file() or not os.access(self.binary, os.X_OK):
                raise UnexpectedNativeDisplay('Native Vision precompile did not produce an executable')
        else:
            self.binary = compiler_folder/'springboard-vision'
            swift = Path(__file__).with_name('ios')/'SpringBoardVision.swift'
            subprocess.run(['xcrun','swiftc','-Onone',str(swift),'-o',str(self.binary)],
                           check=True,timeout=240)

    def visit(self, label):
        n = len(self.shared.visits)
        directory = self.shared.directory
        png = directory/f'{n:02}-vision-{label}.png'
        sim('io', self.shared.udid, 'screenshot', str(png))
        if png_size(png) != DIMENSIONS:
            raise UnexpectedNativeDisplay('iPhone output geometry changed')
        record = {'checkpoint':f'vision-{label}','png':png.name,'pngSHA256':digest(png),
                  'springboard':False,'proofMethod':'native-display-vision'}
        self.shared.visits.append(record)
        extract = subprocess.check_output([str(self.binary),str(png)],timeout=25)
        if len(extract) > 150_000:
            raise UnexpectedNativeDisplay('Native text evidence too large')
        data = json.loads(extract)
        path = directory/f'{n:02}-vision-{label}.json'
        path.write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n')
        record['vision'] = path.name
        native = home_icons(data)
        if len(native) >= 2:
            record.update(springboard=True,nativeHomeWitness=native)
        return data

    def choose(self, data, labels, condition=lambda _row: True):
        row = find(data,labels,condition)
        if row is None:
            raise UnexpectedNativeDisplay('Native control missing: ' + '/'.join(labels))
        x,y = coordinate(row)
        self.shared.ios('tap','-x',x,'-y',y)
        time.sleep(1.0)

    def record_add(self):
        self.shared.ios('button','home')
        time.sleep(1)
        home = self.visit('home-before-add')
        if all(find(home, names) for names in (OPEN_MODAL,CANCEL,OPEN)):
            # Discovered in run 16631611033. Never cancel an unrelated popup.
            self.choose(home,CANCEL)
            self.shared.ios('button','home')
            time.sleep(1)
            home = self.visit('home-after-journal-open-alert')
        if len(home_icons(home)) < 2 or find(home,TIMER):
            raise UnexpectedNativeDisplay('Not a clean, optically confirmed SpringBoard Home Screen')
        movie = self.shared.directory/'home-vision-add-small-timer.mp4'
        video = subprocess.Popen(['xcrun','simctl','io',self.shared.udid,'recordVideo',
                                  '--codec=h264','--force',str(movie)])
        keep = False
        try:
            time.sleep(.8)
            x,y = safe_home_background(home)
            self.shared.ios('long-press','-x',x,'-y',y,'--duration','1.0')
            time.sleep(1)
            jiggle = self.visit('home-long-press')
            if find(jiggle, HOME_EDIT):
                self.choose(jiggle, HOME_EDIT)
                jiggle = self.visit('home-enter-edit')
            if not find(jiggle, ADD):
                self.choose(jiggle, EDIT)
                jiggle = self.visit('home-edit-menu')
            self.choose(jiggle, ADD)
            gallery = self.visit('home-widget-gallery')
            self.choose(gallery, SEARCH)
            self.shared.ios('type','Journal')
            time.sleep(1.2)
            result = self.visit('home-widget-search')
            query = find(gallery,SEARCH)
            threshold = query['y'] + query['height'] + 33
            self.choose(result,('Journal',),lambda row: row['y']>threshold)
            carousel = self.visit('home-journal-carousel')
            if not find(carousel,TIMER) or not (find(carousel,SMALL) or small_geometry(carousel)):
                raise UnexpectedNativeDisplay('Cannot determine that the real gallery shows the Small timer')
            self.choose(carousel,ADD)
            added = self.visit('home-added')
            if find(added,DONE):
                self.choose(added,DONE)
            else:
                self.shared.ios('button','home')
                time.sleep(1.0)
            first = self.visit('home-visible-small-timer')
            if not live_small(first):
                raise UnexpectedNativeDisplay('Live timer and Small geometry not confirmed')
            time.sleep(3)
            second = self.visit('home-visible-small-timer-after')
            if not live_small(second):
                raise UnexpectedNativeDisplay('Live timer not confirmed at recording end')
            keep = True
        finally:
            try:
                if video.poll() is None:
                    video.send_signal(signal.SIGINT)
                video.wait(timeout=20)
            except subprocess.TimeoutExpired:
                video.kill()
                video.wait()
                keep = False
                raise
            finally:
                if not keep:
                    movie.unlink(missing_ok=True)
        if not movie.is_file() or movie.stat().st_size < 4096:
            raise UnexpectedNativeDisplay('Native screen recorder did not produce video')
        self.shared.native_recordings.append({
            'journey':'home-vision-add-small-timer','kind':'timer','family':'small',
            'screen':'home','appearance':'light','mp4':movie.name,'sha256':digest(movie),
            'confirmedBy':'actual simulator Home icons, native app gallery, visible timer phrases and Small geometry',
            'proofMethod':'native-display-vision',
        })
