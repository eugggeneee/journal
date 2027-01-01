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
from ios_capture_supervisor import guarded_capture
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


def allowed_scenes(app, *, wide=False, palette=False):
    """Reject unknown callbacks before calling simctl, including widget previews."""
    if wide:
        from landscape_spec import SCENES
        return {*SCENES, 'orientation-probe'}
    if os.environ.get('JOURNAL_APP_DEVICE_RECEIPT'):
        from app_capture import scenes
        return set(scenes(app))
    from pack import names
    ids = ['default'] if palette else json.loads((app / 'assets/icons/icons.json').read_text())
    return set(names(ids))


def capture(app, output, profile=None, *, compact=False):
    from app_prepare import capture_clock, capture_artwork_args
    allowed = allowed_scenes(app, wide=bool(profile))
    if profile == 'ipad':
        prepare_rotation()
    device, info = create_device(PROFILES[profile]['model'] if profile else 'iPhone 17')
    if profile:
        info = landscape_device(profile)
    output.mkdir(parents=True, exist_ok=True)
    (output/'device.json').write_text(json.dumps(info, ensure_ascii=False), encoding='utf-8')

    orientation = (NativeFrame((info['width'], info['height']), verify_display_edges=profile == 'ipad')
                   if profile else None)

    callbacks = 0
    initial_pngs = frozenset(output.rglob('*.png'))

    def pristine():
        return callbacks == 0 and frozenset(output.rglob('*.png')) == initial_pngs

    class Capture(BaseHTTPRequestHandler):
        def do_POST(self):
            nonlocal callbacks
            callbacks += 1
            if (not re.fullmatch(r'/(light|dark)/[A-Za-z0-9-]+', self.path)
                    or self.path.split('/')[-1] not in allowed):
                self.send_error(400)
                return
            dest = output / (self.path[1:] + '.png')
            from app_supplement_identity import shard
            if shard() is not None and dest.exists():
                self.send_error(409, 'Repeated isolated native supplement callback')
                return
            probe = orientation is not None and dest.stem == 'orientation-probe'
            try:
                if os.environ.get("JOURNAL_APP_DEVICE_RECEIPT"):
                    from app_ios_evidence import observe
                    observe(device,app)
                if orientation:
                    orientation.confirm_view(self.headers.get('x-journal-view'))
                dest.parent.mkdir(exist_ok=True)
                # Дождаться композиции SpringBoard после последнего Flutter-кадра.
                def take():
                    subprocess.run(['xcrun', 'simctl', 'io', device, 'screenshot', str(dest)],
                                   check=True, timeout=25 if probe else 130)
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
        guarded_capture(['flutter','test','--no-pub','-d',device,'--reporter','expanded',version,
                        '--dart-define=JOURNAL_CLOCK=' + capture_clock(app),
                        *capture_artwork_args(app),*only,target],
                       app, output.parent / f'capture-{profile or "portrait"}.log', device,
                       pristine=pristine, total_timeout=3600)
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
    from app_supplement_identity import shard
    from capture_input import prepare_gallery_input
    if not args.profile:
        if shard() is None:
            prepare_gallery_input(args.app / 'integration_test/journal_screens_test.dart')
        capture(args.app.resolve(), args.output.resolve())

    if args.landscape or args.profile:
        app = args.app.resolve()
        import shutil
        import plistlib

        shutil.copyfile(Path(__file__).with_name('landscape.dart.in'),
                        app / 'integration_test/journal_landscape_test.dart')
        prepare_gallery_input(app / 'integration_test/journal_landscape_test.dart')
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
