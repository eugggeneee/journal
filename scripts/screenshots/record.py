"""Снять настоящий экран только после подтверждения готовности Flutter-кадра."""
import argparse
import json
import os
import re
import subprocess
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from threading import Thread

from landscape_spec import COMPACT_SCENES, PROFILES, device as landscape_device
from frame_orientation import NativeFrame
from rotate_device import prepare_rotation, rotate_device


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def create_device(model):
    inventory = json.loads(run('xcrun', 'simctl', 'list', '--json'))
    types = {row['identifier']: row['name'] for row in inventory['devicetypes']}
    choices = []
    for runtime in inventory['runtimes']:
        if not runtime['isAvailable'] or not runtime['identifier'].split('.')[-1].startswith('iOS-'):
            continue
        for device in runtime.get('supportedDeviceTypes', []):
            ident = device['identifier']
            name = types.get(ident, device['name'])
            if name == model and runtime['version'] == '26.2':
                choices.append((ident, runtime['identifier'], name, runtime['version']))
    if not choices:
        raise RuntimeError(f'Галерея требует симулятор {model} с iOS 26.2')
    typ, runtime, name, version = choices[0]
    udid = run('xcrun', 'simctl', 'create', 'Journal pack', typ, runtime)
    try:
        run('xcrun', 'simctl', 'boot', udid)
        run('open', '-a', run('xcode-select', '-p') + '/Applications/Simulator.app',
            '--args', '-CurrentDeviceUDID', udid)
        subprocess.run(['xcrun', 'simctl', 'bootstatus', udid, '-b'], timeout=720, check=True)
        run('xcrun', 'simctl', 'spawn', udid, 'defaults', 'write', 'NSGlobalDomain', 'AppleLanguages', '-array', 'ru', 'en')
        run('xcrun', 'simctl', 'spawn', udid, 'defaults', 'write', 'NSGlobalDomain', 'AppleLocale', 'ru_BY')
        os.environ['TZ'] = 'Europe/Minsk'
        os.environ['SIMCTL_CHILD_TZ'] = 'Europe/Minsk'
        signal = ('--cellularBars', '4') if model.startswith('iPhone') else ()
        run('xcrun', 'simctl', 'status_bar', udid, 'override', '--time', '11:10', '--batteryState',
            'discharging', '--batteryLevel', '100', '--wifiBars', '3', *signal)
    except (OSError, subprocess.SubprocessError):
        for action in ('shutdown', 'delete'):
            subprocess.run(['xcrun', 'simctl', action, udid], check=False)
        raise
    return udid, {'model': name, 'environment': 'iOS Simulator', 'os': version}


def capture(app, output, profile=None, *, compact=False):
    if profile == 'ipad':
        prepare_rotation()
    started = time.monotonic()
    device, info = create_device(PROFILES[profile]['model'] if profile else 'iPhone 17')
    print(f'Native boot/setup: {time.monotonic()-started:.2f} seconds', flush=True)
    if profile:
        info = landscape_device(profile)
    output.mkdir(parents=True, exist_ok=True)
    (output/'device.json').write_text(json.dumps(info, ensure_ascii=False), encoding='utf-8')

    orientation = (NativeFrame((info['width'], info['height']), verify_display_edges=profile == 'ipad')
                   if profile else None)

    class Capture(BaseHTTPRequestHandler):
        def do_POST(self):
            if not re.fullmatch(r'/(light|dark)/[A-Za-z0-9-]+', self.path):
                self.send_error(400)
                return
            dest = output / (self.path[1:] + '.png')
            probe = orientation is not None and dest.stem == 'orientation-probe'
            try:
                if orientation:
                    orientation.confirm_view(self.headers.get('x-journal-view'))
                dest.parent.mkdir(exist_ok=True)
                # Дождаться композиции SpringBoard после последнего Flutter-кадра.
                def take():
                    subprocess.run(['xcrun', 'simctl', 'io', device, 'screenshot', str(dest)],
                                   check=True, timeout=25 if probe else 130)
                if not getattr(self.server, 'first_scene', False):
                    self.server.first_scene = True
                    print(f'Build/install/ready: {time.monotonic()-server_start:.2f} seconds', flush=True)
                if probe:
                    rotate = (lambda: rotate_device(device)) if profile == 'ipad' and orientation.raw_size is None else None
                    orientation.capture_probe(dest, take, rotate=rotate)
                else:
                    time.sleep(.25)
                    take()
                    if orientation:
                        orientation.normalize(dest)
                self.send_response(204)
                self.end_headers()
            except (OSError, ValueError, subprocess.SubprocessError) as exc:
                self.send_error(500, str(exc))

    server_start = time.monotonic()
    server = HTTPServer(('127.0.0.1',8765), Capture)
    thread = Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        target = ('integration_test/journal_landscape_test.dart' if profile
                  else 'integration_test/journal_screens_test.dart')
        version = '--dart-define=JOURNAL_VERSION=' + os.environ['TAG'][1:]
        # Intel runners need time for a cold Xcode build before the screenshot test starts.
        only = ([f'--dart-define=JOURNAL_LANDSCAPE_POSTER_SCENE={COMPACT_SCENES[profile]}']
                if compact and profile else [])
        if os.environ.get('JOURNAL_APP_SMOKE') == 'true':
            if profile:
                raise ValueError('Smoke requires a portrait phone')
            only.append('--dart-define=JOURNAL_APP_SMOKE=true')
        subprocess.run(['flutter','test','--no-pub','-d',device,'--reporter','expanded',version,
                        '--dart-define=JOURNAL_CLOCK=2026-11-18T11:10:00',*only,target],
                       cwd=app,check=True,timeout=3600)
    finally:
        server.shutdown()
        server.server_close()
        subprocess.run(['xcrun','simctl','shutdown',device])
        subprocess.run(['xcrun','simctl','delete',device])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('app', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--landscape', action='store_true')
    parser.add_argument('--profile', choices=PROFILES, help='Capture one landscape model without reshooting portrait')
    args = parser.parse_args()
    if not args.profile:
        capture(args.app.resolve(), args.output.resolve())

    if args.landscape or args.profile:
        app = args.app.resolve()
        import shutil
        import plistlib

        shutil.copyfile(Path(__file__).with_name('landscape.dart.in'),
                        app / 'integration_test/journal_landscape_test.dart')
        # Startup must permit rotation for iPhone, and iPad must be full screen
        # for the UIKit orientation API. Only adjust the capture checkout.
        config = app / 'ios/Runner/Info.plist'
        with config.open('rb') as file:
            preferences = plistlib.load(file)
        for key in ('UISupportedInterfaceOrientations', 'UISupportedInterfaceOrientations~ipad'):
            directions = preferences.setdefault(key, [])
            if 'UIInterfaceOrientationLandscapeRight' not in directions:
                directions.append('UIInterfaceOrientationLandscapeRight')
        preferences['UIRequiresFullScreen'] = True
        with config.open('wb') as file:
            plistlib.dump(preferences, file)
        for profile in ([args.profile] if args.profile else PROFILES):
            capture(app, args.output.resolve() / 'landscape' / profile, profile,
                    compact=args.landscape and not args.profile)
