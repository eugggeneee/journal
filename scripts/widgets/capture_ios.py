#!/usr/bin/env python3
"""Capture actual Home/Lock Screen widgets from a visible iPhone 17 Simulator.

The operator selects WidgetKit widgets on the native Home/Lock Screen; no mock
SwiftUI gallery, no overlay, no fixture rendering replaces SpringBoard.
"""
import argparse
import hashlib
import json
import plistlib
import re
import signal
import struct
import subprocess
import time
from pathlib import Path

APP = 'eugggeneee.journal'
HOME = {
    'timer': ('small', 'medium'), 'next': ('small', 'medium'),
    'progress': ('small', 'medium', 'large'), 'agenda': ('small', 'medium', 'large'),
    'week': ('small', 'medium', 'large'), 'summary': ('small', 'medium', 'large'),
    'assignments': ('small', 'medium', 'large'), 'deadline': ('small', 'medium'),
    'average': ('small', 'medium'), 'allowance': ('small', 'medium'),
    'quickAdd': ('small', 'medium'), 'teacher': ('small', 'medium', 'large'),
    'changes': ('small', 'medium', 'large'),
}
LOCK = {
    'lockTimer': ('circular', 'rectangular'), 'lockNext': ('inline', 'rectangular'),
    'lockProgress': ('circular', 'rectangular'), 'lockDay': ('inline', 'rectangular'),
    'lockOpen': ('inline', 'circular', 'rectangular'),
}
LABEL = {
    'timer':'До звонка', 'next':'Следующая пара', 'progress':'Ход дня', 'agenda':'Расписание дня',
    'week':'Учебная неделя', 'summary':'Учебный день', 'assignments':'Задания', 'deadline':'Ближайший срок',
    'average':'Средний балл', 'allowance':'Запас часов', 'quickAdd':'Быстрая запись',
    'teacher':'Преподаватель', 'changes':'Изменения', 'lockOpen':'Открыть Journal',
    'lockTimer':'До звонка', 'lockNext':'Следующая пара', 'lockProgress':'Ход дня',
    'lockDay':'Учебный день',
}
DIMENSIONS = (1206, 2622)


def matrix():
    return [
        {'screen':'home', 'kind':kind, 'family':family, 'appearance':mode, 'title':LABEL[kind]}
        for mode in ('light', 'dark') for kind, sizes in HOME.items() for family in sizes
    ] + [
        {'screen':'lock', 'kind':kind, 'family':family, 'appearance':'system', 'title':LABEL[kind]}
        for kind, sizes in LOCK.items() for family in sizes
    ]


def key(row):
    return '-'.join(row[name] for name in ('screen', 'kind', 'family', 'appearance'))


def digest(path):
    with open(path, 'rb') as handle:
        return hashlib.file_digest(handle, 'sha256').hexdigest()


def sim(*arguments):
    return subprocess.check_output(['xcrun', 'simctl', *arguments], text=True, timeout=90).strip()


def inventory(udid):
    all_devices = json.loads(sim('list', 'devices', 'booted', '--json'))['devices']
    profile = next(((runtime, device) for runtime, devices in all_devices.items()
                    for device in devices if device['udid'] == udid), None)
    if not profile or profile[0] != 'com.apple.CoreSimulator.SimRuntime.iOS-26-2' or (
            profile[1].get('deviceTypeIdentifier') != 'com.apple.CoreSimulator.SimDeviceType.iPhone-17'):
        raise ValueError('Capture requires the actual iPhone 17 Simulator running iOS 26.2')


def png_size(file):
    header = file.read_bytes()[:24]
    if len(header) != 24 or header[:8] != b'\x89PNG\r\n\x1a\n' or header[12:16] != b'IHDR':
        raise ValueError('Native PNG header is invalid')
    return struct.unpack('>II', header[16:24])


def main(args):
    rows = matrix()
    if args.plan:
        print(json.dumps(rows, indent=2, ensure_ascii=False))
        return
    if not args.udid or not args.output or not args.commit or not re.fullmatch('[a-f0-9]{40}', args.commit):
        raise SystemExit('Pass exact --udid, --output and --commit for native capture')
    inventory(args.udid)
    bundle = Path(sim('get_app_container', args.udid, APP, 'app'))
    with (bundle / 'PlugIns' / 'JournalWidgets.appex' / 'Info.plist').open('rb') as file:
        extension = plistlib.load(file)
    if extension.get('JournalWidgetBuildSHA') != args.commit:
        raise ValueError('Installed widget extension does not match the requested commit')
    args.output.mkdir(parents=True, exist_ok=True)
    manifest_path = args.output / 'manifest.json'
    fixed = dict(schema='journal-widgetkit-native-capture/v1', commit=args.commit,
                 model='iPhone 17', os='26.2', environment='iOS Simulator',
                 host='SpringBoard', seededDemoData=True)
    manifest = json.loads(manifest_path.read_text()) if manifest_path.exists() else {**fixed, 'captures': []}
    if any(manifest.get(k) != val for k, val in fixed.items()):
        raise ValueError('This capture directory belongs to another build or simulator')
    if args.seed:
        sim('launch', '--terminate-running-process', args.udid, APP, '--journal-widget-fixture')
    existing = {key(row) for row in manifest['captures']}
    for row in rows:
        ident = key(row)
        if ident in existing or (args.only and ident not in args.only):
            continue
        if row['appearance'] != 'system':
            sim('ui', args.udid, 'appearance', row['appearance'])
        print(f"\n{ident}: «{row['title']}». Set the actual widget in Simulator and leave editing mode.")
        if input('Enter after visually confirming it, or s to skip: ').strip().lower() == 's':
            continue
        png = args.output / f'{ident}.png'
        mp4 = args.output / f'{ident}.mp4'
        sim('io', args.udid, 'screenshot', str(png))
        if png_size(png) != DIMENSIONS:
            raise ValueError(f'Native iPhone frame has the wrong geometry: {png.name}')
        png_sha = digest(png)
        if png_sha in {entry['pngSHA256'] for entry in manifest['captures']}:
            raise ValueError('Identical native frame was already recorded; select the correct widget')
        recorder = subprocess.Popen(['xcrun','simctl','io',args.udid,'recordVideo',
                                     '--codec=h264','--force',str(mp4)])
        try:
            time.sleep(args.seconds)
        finally:
            if recorder.poll() is None:
                recorder.send_signal(signal.SIGINT)
            try:
                recorder.wait(timeout=30)
            except subprocess.TimeoutExpired:
                recorder.kill()
                recorder.wait()
                raise
        if not mp4.is_file() or mp4.stat().st_size < 4096:
            raise ValueError(f'Native simulator did not produce video: {mp4.name}')
        manifest['captures'].append({**row, 'png':png.name, 'pngSHA256':png_sha,
                                     'mp4':mp4.name, 'mp4SHA256':digest(mp4)})
        manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + '\n')
    print(f"Captured {len(manifest['captures'])}/{len(rows)} native placements.")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--plan', action='store_true')
    parser.add_argument('--udid')
    parser.add_argument('--output', type=Path)
    parser.add_argument('--commit')
    parser.add_argument('--seed', action='store_true')
    parser.add_argument('--only', action='append')
    parser.add_argument('--seconds', default=6, type=int, choices=range(3, 21), metavar='3..20')
    main(parser.parse_args())
