#!/usr/bin/env python3
"""Bounded native SpringBoard diagnostic; records only a confirmed placement."""
import argparse
import hashlib
import io
import json
import os
import plistlib
import re
import signal
import subprocess
import sys
import tarfile
import tempfile
import time
from pathlib import Path
from urllib.request import urlopen

from capture_ios import APP, DIMENSIONS, digest, inventory, png_size, sim

PIN = 'v0.16.1'
PIN_SHA = '7669a9329b6f68aee4d2ff03d492c184446123733ae7009e3e246e6aa462022d'
PIN_URL = f'https://github.com/lycorp-jp/sim-use/releases/download/{PIN}/sim-use-{PIN}.tar.gz'
LIMIT = 40 * 1024 * 1024

SPRINGBOARD = {'springboard', 'home screen', 'lock screen', 'экран «домой»',
               'экран «домой» и блокировка', 'экран блокировки'}
HOME_EDIT = ('Edit Home Screen', 'Изменить экран «Домой»', 'Изменить экран «Домой» и блокировки')
EDIT = ('Edit', 'Изменить')
ADD = ('Add Widget', 'Добавить виджет')
DONE = ('Done', 'Готово')
SEARCH = ('Search Widgets', 'Поиск виджетов', 'Search', 'Поиск')
CUSTOMIZE = ('Customize', 'Настроить')
MODE_LOCK = ('Lock Screen', 'Экран блокировки')
LOCK_ADD = ('Add Widgets', 'Добавить виджеты')
TIMER = ('До звонка',)
TIMER_PHASES = ('До конца пары', 'До конца перерыва', 'До начала пары')
SMALL = ('Small', 'Small Widget', 'Малый', 'Маленький', 'Малый виджет', 'Маленький виджет')


class UnexpectedUI(RuntimeError):
    """Stop when an expected native control is not uniquely observable."""


def install_tool(folder):
    with urlopen(PIN_URL, timeout=30) as response:
        payload = response.read(LIMIT + 1)
    if len(payload) > LIMIT or hashlib.sha256(payload).hexdigest() != PIN_SHA:
        raise ValueError('sim-use does not match the repository-approved artifact')
    with tarfile.open(fileobj=io.BytesIO(payload), mode='r:gz') as archive:
        archive.extractall(folder, filter='data')
    binary = folder / 'sim-use'
    if not binary.is_file() or not os.access(binary, os.X_OK):
        raise ValueError('Pinned sim-use executable missing')
    return binary


def fold(value):
    return str(value or '').casefold().strip().replace('“', '«').replace('”', '»')


def bbox(data):
    if not isinstance(data, dict):
        return None
    if isinstance(data.get('origin'), dict) and isinstance(data.get('size'), dict):
        data = {**data['origin'], **data['size']}
    try:
        box = tuple(float(data.get(key, data.get(alias))) for key, alias in
                    (('x', 'left'), ('y', 'top'), ('w', 'width'), ('h', 'height')))
    except (TypeError, ValueError):
        return None
    return box


def is_springboard(data):
    package = fold(data.get('appPackage'))
    return package == 'com.apple.springboard' or (not package and fold(data.get('appLabel')) in SPRINGBOARD)


def unique_alias(data, labels, roles=None):
    labels = {fold(label) for label in labels}
    roles = {fold(role) for role in roles} if roles else None
    found = []
    for row in data.get('entries', []):
        if fold(row.get('label')) not in labels:
            continue
        if roles and fold(row.get('role')) not in roles:
            continue
        aliases = row.get('aliases')
        raw = str(aliases.get('at', '')) if isinstance(aliases, dict) else ''
        if re.fullmatch(r'@?[1-9][0-9]{0,3}', raw):
            found.append('@' + raw.lstrip('@'))
    return found[0] if len(set(found)) == 1 else None


def has(data, labels):
    return bool({fold(x) for x in labels} & {fold(row.get('label')) for row in data.get('entries', [])})


def timer_present(data):
    """A gallery preview is not a real installed widget; need live content and no editor."""
    return (is_springboard(data) and has(data, TIMER) and has(data, TIMER_PHASES)
            and not has(data, (*ADD, *DONE, *SEARCH)))


def empty_home_point(data):
    frame = bbox(data.get('screen'))
    if frame is None:
        return None
    _, _, width, height = frame
    if not (360 <= width <= 470 and 760 <= height <= 980):
        return None
    controls = []
    for item in data.get('entries', []):
        hit = bbox(item.get('frame'))
        if hit and 4 < hit[2] < width * .8 and 4 < hit[3] < height * .7:
            controls.append(hit)
    if not controls:
        return None
    for hy in (.78, .76, .73, .67, .62):
        for wx in (.50, .26, .74, .10, .90):
            x, y = round(width * wx), round(height * hy)
            if not any(a - 6 <= x <= a + c + 6 and b - 6 <= y <= b + d + 6 for a,b,c,d in controls):
                return x, y
    return None


class Probe:
    def __init__(self, tool, udid, directory):
        self.tool, self.udid, self.directory = tool, udid, directory
        self.limit = 36
        self.visits = []
        self.native_recordings = []

    def ios(self, *args):
        if self.limit <= 0:
            raise UnexpectedUI('Interaction budget exhausted')
        self.limit -= 1
        # v0.16.1 exposes long-press as a top-level alias but not under `ios`.
        namespace = [] if args[0] == 'long-press' else ['ios']
        # A stuck AX request previously left the per-device daemon unable to
        # service later HID requests. Isolate calls; the pinned tool keeps
        # successful @alias snapshots on disk, not only in daemon memory.
        env = {**os.environ, 'SIM_USE_NO_DAEMON': '1', 'SIM_USE_NO_CRASH_DETECT': '1'}
        completed = subprocess.run([str(self.tool), *namespace, *args, '--device', self.udid, '--json'],
                                   check=True, capture_output=True, timeout=35, text=True, env=env)
        if len(completed.stdout) > 400_000:
            raise UnexpectedUI('Accessibility output too large')
        envelope = json.loads(completed.stdout)
        if not envelope.get('ok', False):
            raise UnexpectedUI(f'Native command did not succeed: {args[0]}')
        result = envelope.get('data')
        return result if isinstance(result, dict) else {}

    def inspect(self, checkpoint, *, required=True):
        ordinal = len(self.visits)
        native = self.directory / f'{ordinal:02}-{checkpoint}.png'
        # Native screen capture works independently of accessibility; preserve
        # the actual state for diagnosis even if this stage's AX service hangs.
        sim('io', self.udid, 'screenshot', str(native))
        if png_size(native) != DIMENSIONS:
            raise UnexpectedUI('Unexpected screenshot geometry')
        record = {'checkpoint': checkpoint, 'png': native.name,
                  'pngSHA256': digest(native), 'springboard': False}
        self.visits.append(record)
        try:
            # Reduce blind-zone recovery on dense SpringBoard surfaces.
            data = self.ios('ui', '--no-raw', '--max-probes', '24')
        except (subprocess.SubprocessError, OSError, ValueError) as error:
            record['axError'] = type(error).__name__
            raise
        destination = self.directory / f'{ordinal:02}-{checkpoint}.json'
        destination.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n')
        record.update(ax=destination.name, springboard=is_springboard(data))
        if required and not is_springboard(data):
            raise UnexpectedUI(f'{checkpoint}: foreground is not verified SpringBoard')
        return data

    def choose(self, data, labels, roles=None, verb='tap'):
        alias = unique_alias(data, labels, roles)
        if alias is None:
            raise UnexpectedUI('Missing or ambiguous control: ' + '/'.join(labels))
        self.ios(verb, alias)
        time.sleep(.8)

    def home(self, try_record=False):
        self.ios('button', 'home')
        time.sleep(2)
        data = self.inspect('home')
        if not has(data, (*ADD, *EDIT)):
            point = empty_home_point(data)
            if point:
                self.ios('long-press', '-x', str(point[0]), '-y', str(point[1]), '--duration', '1.0')
            else:
                self.choose(data, ('Journal',), verb='long-press')
            time.sleep(1.0)
            data = self.inspect('home-hold')
        if has(data, HOME_EDIT):
            self.choose(data, HOME_EDIT)
            data = self.inspect('home-jiggle')
        if not has(data, ADD):
            self.choose(data, EDIT)
            data = self.inspect('home-edit-menu')
        self.choose(data, ADD)
        data = self.inspect('home-widget-gallery')
        alias = unique_alias(data, ('Journal',), ('Button', 'Cell', 'ListItem'))
        if alias is None:
            self.choose(data, SEARCH, ('SearchField', 'TextField'))
            self.ios('type', 'Journal')
            time.sleep(1.2)
            data = self.inspect('home-gallery-journal-query')
            alias = unique_alias(data, ('Journal',), ('Button', 'Cell', 'ListItem'))
        if alias is None:
            raise UnexpectedUI('Search did not expose a unique Journal widget gallery item')
        self.ios('tap', alias)
        time.sleep(1.2)
        data = self.inspect('home-journal-carousel')
        # First-pass mode does not blindly choose a card. Record only when the
        # OS exposes both the intended widget and the actual Small size.
        if not try_record:
            return
        if not has(data, TIMER) or not has(data, SMALL):
            raise UnexpectedUI('First Home card is not explicitly the Small timer; no capture labeled')
        self.choose(data, ADD)
        data = self.inspect('home-timer-added')
        if has(data, DONE):
            self.choose(data, DONE)
        else:
            self.ios('button', 'home')
            time.sleep(1)
        data = self.inspect('home-timer-visible')
        if not timer_present(data):
            raise UnexpectedUI('Placed timer not confirmed by SpringBoard accessibility')
        self.record_home_timer()

    def lock(self):
        # Xcode's debug host does not install accessories on a Lock Screen.
        self.ios('button', 'home')
        self.ios('button', 'lock')
        time.sleep(1)
        self.ios('button', 'lock')
        time.sleep(2)
        data = self.inspect('lock-awake')
        frame = bbox(data.get('screen'))
        if not frame or not (360 <= frame[2] <= 470 and 760 <= frame[3] <= 980):
            raise UnexpectedUI('No expected portrait Lock Screen geometry')
        # On this fresh unmanaged simulator, the area below the clock is blank.
        # Only send one hold and continue if the real Customize control appears.
        self.ios('long-press', '-x', str(round(frame[2] * .50)),
                 '-y', str(round(frame[3] * .44)), '--duration', '1.0')
        time.sleep(1.2)
        data = self.inspect('lock-wallpaper-picker')
        self.choose(data, CUSTOMIZE)
        data = self.inspect('lock-customize-options')
        if has(data, MODE_LOCK):
            self.choose(data, MODE_LOCK)
            data = self.inspect('lock-customize-canvas')
        if has(data, LOCK_ADD):
            self.choose(data, LOCK_ADD)
            self.inspect('lock-widget-gallery')
        else:
            raise UnexpectedUI('Native Lock Screen widget region not accessible on this host yet')

    def record_home_timer(self):
        path = self.directory / 'home-timer-small-light.mp4'
        process = subprocess.Popen(['xcrun', 'simctl', 'io', self.udid, 'recordVideo',
                                    '--codec=h264', '--force', str(path)])
        try:
            time.sleep(5)
        finally:
            if process.poll() is None:
                process.send_signal(signal.SIGINT)
            try:
                process.wait(timeout=20)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
                raise
        if not path.is_file() or path.stat().st_size < 4096:
            raise UnexpectedUI('No usable native movie')
        evidence = self.inspect('home-timer-after-record')
        if not timer_present(evidence):
            path.unlink(missing_ok=True)
            raise UnexpectedUI('Timer changed during recording; invalid clip removed')
        self.native_recordings.append({'kind':'timer', 'family':'small', 'appearance':'light',
                                       'screen':'home', 'mp4':path.name, 'sha256':digest(path),
                                       'confirmedBy':'SpringBoard timer labels before and after plus native small carousel evidence'})


def main(args):
    inventory(args.udid)
    args.output.mkdir(parents=True, exist_ok=True)
    bundle = Path(sim('get_app_container', args.udid, APP, 'app'))
    with (bundle / 'PlugIns' / 'JournalWidgets.appex' / 'Info.plist').open('rb') as file:
        extension = plistlib.load(file)
    commit = extension.get('JournalWidgetBuildSHA')
    if commit != args.commit or not re.fullmatch(r'[a-f0-9]{40}', str(commit)):
        raise ValueError('Installed extension does not match exact build revision')
    sim('ui', args.udid, 'appearance', 'light')
    with tempfile.TemporaryDirectory(prefix='journal-springboard-') as tmp:
        probe = Probe(install_tool(Path(tmp)), args.udid, args.output)
        results = {}
        def stage(label, fn):
            try:
                fn()
                results[label] = 'inventory reached'
            except (UnexpectedUI, subprocess.SubprocessError, ValueError, OSError) as exc:
                results[label] = f'Stopped safely: {type(exc).__name__}: {exc}'

        stage('home', lambda: probe.home(args.attempt_home_clip))
        if args.attempt_home_clip and not any(
                row.get('screen') == 'home' for row in probe.native_recordings):
            from springboard_vision_fallback import VisionCapture
            stage('homeVisionFallback', lambda: VisionCapture(probe, Path(tmp)).record_add())
        stage('lock', probe.lock)
        summary = {
            'schema':'journal-widgetkit-springboard-probe/v1', 'commit':commit,
            'model':'iPhone 17', 'os':'26.2', 'environment':'iOS Simulator',
            'screenEvidence':probe.visits, 'results':results, 'confirmedClips':probe.native_recordings,
            'claim':'This is a diagnostics run; absence of a confirmed clip is not a capture.',
        }
        (args.output/'probe.json').write_text(json.dumps(summary, indent=2, ensure_ascii=False)+'\n')
        print(json.dumps(results, ensure_ascii=False))
        if not probe.visits:
            raise SystemExit('No native screen inventory was acquired')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--udid', required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--commit', required=True)
    parser.add_argument('--attempt-home-clip', action='store_true')
    main(parser.parse_args())
