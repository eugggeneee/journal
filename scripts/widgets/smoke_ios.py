#!/usr/bin/env python3
"""Exercise the native app-group writer and optionally inspect SpringBoard."""
import hashlib
import json
import plistlib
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


def group_container(udid):
    text = sim('get_app_container', udid, APP_ID, GROUP)
    folder = Path(text)
    if not folder.is_dir():
        raise ValueError(f'No simulator App Group for {APP_ID}')
    return folder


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
        snapshot = group_container(udid) / 'widget-snapshot-v1.json'
        started = time.monotonic()
        while not snapshot.is_file() and time.monotonic() - started < 60:
            time.sleep(.5)
        raw = snapshot.read_bytes()
        value = json.loads(raw)
        assert value['v'] == 1 and value['configured'] and len(value['days']) == 7
        assert value['validUntil'] > value['generatedAt']
        ext = bundle / 'PlugIns' / 'JournalWidgets.appex' / 'Info.plist'
        extension = plistlib.loads(ext.read_bytes())
        assert extension['JournalWidgetGroup'] == GROUP
        assert extension['CFBundleIdentifier'] == APP_ID + '.widgets'
        stage = 'dispatch app link'
        sim('openurl', udid, 'journal-widget://open/schedule')
        result = {
            'schema': 'journal-widgetkit-smoke/v1', 'commit': extension['JournalWidgetBuildSHA'],
            'model': profile['model'], 'os': profile['os'], 'environment': profile['environment'],
            'bundleVersion': extension['CFBundleVersion'], 'bundleIdentifier': extension['CFBundleIdentifier'],
            'appGroupWrite': True, 'snapshotSHA256': hashlib.sha256(raw).hexdigest(),
            'openURLDispatched': True,
            'claims': 'App-group writer and native bundle, not WidgetKit views or signed hardware',
        }
        (output / 'proof.json').write_text(json.dumps(result, indent=2) + '\n')
        if springboard:
            stage = 'SpringBoard probe'
            subprocess.run(
                [sys.executable, str(Path(__file__).with_name('springboard_probe.py')),
                 '--udid', udid, '--output', str(output / 'springboard'),
                 '--commit', extension['JournalWidgetBuildSHA'], '--attempt-home-clip'],
                check=True, timeout=360,
            )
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
