#!/usr/bin/env python3
"""Exercise the native app-group writer and optionally inspect SpringBoard."""
import hashlib
import json
import plistlib
import re
import subprocess
import sys
import time
from pathlib import Path

PROFILES = Path(__file__).resolve().parents[1] / 'screenshots'
sys.path.insert(0, str(PROFILES))
from record import create_device  # noqa: E402

APP_ID = 'eugggeneee.journal'
GROUP = 'group.eugggeneee.journal'


def sim(*arguments):
    return subprocess.check_output(['xcrun', 'simctl', *arguments],
                                   text=True, timeout=180).strip()


SNAPSHOT = 'widget-snapshot-v1.json'
WITNESS = 'journal-widget-fixture-report.json'
WITNESS_SCHEMA = 'journal-widget-fixture-witness/v1'


def verify_location(container, reported):
    # The app declares a real OS-returned Group container. Map the verified
    # suffix into this exact simulator, never use arbitrary paths from the app.
    if not isinstance(reported, str):
        raise ValueError('Foundation did not report an App Group location')
    candidate = Path(reported)
    parts = candidate.parts
    if (not candidate.is_absolute() or len(parts) < 6
            or parts[-5:-2] != ('Containers', 'Shared', 'AppGroup') or parts[-1] != SNAPSHOT
            or not re.fullmatch(r'[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}', parts[-2])):
        raise ValueError('Foundation location is not a shared AppGroup snapshot')
    if container.parts[-4:-1] != ('Containers', 'Data', 'Application'):
        raise ValueError('Unrecognized Simulator private app-data path')
    sim_root = container.parents[3].resolve()
    shared = (sim_root / 'Containers' / 'Shared' / 'AppGroup' / parts[-2] / SNAPSHOT).resolve()
    if not shared.is_relative_to(sim_root / 'Containers' / 'Shared' / 'AppGroup'):
        raise ValueError('App Group path escaped the Simulator')
    # Simulator normally provides the host absolute path. A translated iOS
    # mobile path is accepted only through the verified suffix on this device.
    if candidate.resolve() != shared and not any(
            candidate.is_relative_to(Path(prefix)) for prefix in ('/var/mobile', '/private/var/mobile')):
        raise ValueError('App Group belongs to another Simulator')
    return shared


def local_simulator_app_data(udid, *, home=None):
    # The disposable CI simulator uses the default device set. Inspect only its
    # container metadata, not content from other simulators or app containers.
    if not isinstance(udid, str) or not re.fullmatch(
            r'[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}', udid):
        raise ValueError('Invalid native Simulator identifier')
    root = Path(home or Path.home()) / 'Library/Developer/CoreSimulator/Devices'
    application = (root / udid / 'data/Containers/Data/Application').resolve()
    if not application.is_relative_to(root.resolve()):
        raise ValueError('Simulator private containers escaped default device set')
    found = []
    for path in application.glob('*/.com.apple.mobile_container_manager.metadata.plist'):
        if path.is_symlink() or path.parent.is_symlink() or path.parent.resolve().parent != application:
            continue
        try:
            if path.stat().st_size <= 65_536 and plistlib.loads(path.read_bytes()).get('MCMMetadataIdentifier') == APP_ID:
                found.append(path.parent)
        except (OSError, ValueError, AttributeError, plistlib.InvalidFileException):
            continue
    return found[0] if len(found) == 1 else None


def witness_path(udid):
    # On a slow CoreSimulator service, even the documented data lookup may
    # time out. Find the exact app in the known local device set first.
    data = local_simulator_app_data(udid)
    if data is None:
        data = Path(sim('get_app_container', udid, APP_ID, 'data'))
    if not data.is_dir():
        raise ValueError('Simulator did not expose a private app data directory')
    return data, data / 'Library' / 'Caches' / WITNESS


def read_fixture(udid):
    data, witness = witness_path(udid)
    end = time.monotonic() + 100
    while not witness.is_file() and time.monotonic() < end:
        time.sleep(.5)
    if not witness.is_file():
        raise ValueError('Runner did not produce the simulator app-group witness')
    report = json.loads(witness.read_bytes())
    status = report.get('status')
    if report.get('schema') != WITNESS_SCHEMA or status != 'written-and-read':
        raise ValueError(f'Native Foundation App Group check failed: {status}')
    return verify_location(data.resolve(), report.get('snapshotPath')).read_bytes()


def run(bundle, output, springboard=False):
    output.mkdir(parents=True, exist_ok=True)
    udid, profile = create_device('iPhone 17')
    try:
        # A fresh CI simulator already has the runner locale. A blocking
        # defaults/CFPreferences spawn is not needed to prove app installation.
        stage = 'install'
        sim('install', udid, str(bundle))
        stage = 'launch fixture'
        sim('launch', udid, APP_ID, '--journal-widget-fixture')
        stage = 'read App Group fixture'
        raw = read_fixture(udid)
        value = json.loads(raw)
        assert value['v'] == 1 and value['configured'] and len(value['days']) == 7
        assert value['validUntil'] > value['generatedAt']
        ext = bundle / 'PlugIns' / 'JournalWidgets.appex' / 'Info.plist'
        extension = plistlib.loads(ext.read_bytes())
        assert extension['JournalWidgetGroup'] == GROUP
        assert extension['CFBundleIdentifier'] == APP_ID + '.widgets'
        result = {
            'schema': 'journal-widgetkit-smoke/v1', 'commit': extension['JournalWidgetBuildSHA'],
            'model': profile['model'], 'os': profile['os'], 'environment': profile['environment'],
            'bundleVersion': extension['CFBundleVersion'], 'bundleIdentifier': extension['CFBundleIdentifier'],
            'appGroupWrite': True, 'snapshotSHA256': hashlib.sha256(raw).hexdigest(),
            'openURLDispatched': False,
            'claims': 'App-group writer and native bundle, not WidgetKit views or signed hardware',
        }
        (output / 'proof.json').write_text(json.dumps(result, indent=2) + '\n')
        if springboard:
            stage = 'SpringBoard probe'
            try:
                # The first custom-URL invocation presents an OS confirmation
                # sheet that blocks SpringBoard. Record clean UI before it.
                sim('terminate', udid, APP_ID)
                subprocess.run(
                    [sys.executable, str(Path(__file__).with_name('springboard_probe.py')),
                     '--udid', udid, '--output', str(output / 'springboard'),
                     '--commit', extension['JournalWidgetBuildSHA'], '--attempt-home-clip'],
                    check=True, timeout=720,
                )
            except (subprocess.SubprocessError, OSError) as error:
                # The build/install/native Foundation check has passed. A
                # capture tool failure is separate, never a successful clip.
                (output / 'media-error.json').write_text(json.dumps({
                    'schema':'journal-widgetkit-media-error/v1',
                    'commit':extension['JournalWidgetBuildSHA'], 'error':str(error),
                }, indent=2) + '\n')
                print(f'::warning::WidgetKit runtime passed; SpringBoard evidence unavailable: {type(error).__name__}')
        stage = 'dispatch app link'
        sim('openurl', udid, 'journal-widget://open/schedule')
        result['openURLDispatched'] = True
        (output / 'proof.json').write_text(json.dumps(result, indent=2) + '\n')
    except Exception as error:
        (output / 'failure.json').write_text(json.dumps({
            'stage': stage, 'model': profile['model'], 'os': profile['os'],
            'error': str(error),
        }, ensure_ascii=False, indent=2) + '\n')
        raise
    finally:
        for action in ('shutdown', 'delete'):
            subprocess.run(['xcrun', 'simctl', action, udid], check=False, timeout=90)


if __name__ == '__main__':
    run(Path(sys.argv[1]).absolute(), Path(sys.argv[2]), "--springboard" in sys.argv[3:])
