#!/usr/bin/env python3
"""Preserve original Widget App Group metadata for subsequent Apple provisioning.

This produces an ad-hoc entitlement marker, not a device-installable signature.
Never use --deep: Runner and its plug-in each need the explicit same entitlement.
"""
import plistlib
import re
import subprocess
import sys
from pathlib import Path

GROUP = 'group.eugggeneee.journal'
KEY = 'com.apple.security.application-groups'
EXTENSION_ID = 'eugggeneee.journal.widgets'


def document(path):
    return plistlib.loads(path.read_bytes())


def prepare(app, entitlements):
    bundle = document(app / 'Info.plist')
    widget = app / 'PlugIns' / 'JournalWidgets.appex'
    extension = document(widget / 'Info.plist')
    if (bundle['CFBundleIdentifier'] != 'eugggeneee.journal' or
            extension['CFBundleIdentifier'] != EXTENSION_ID or
            extension['NSExtension']['NSExtensionPointIdentifier'] != 'com.apple.widgetkit-extension' or
            bundle.get('JournalWidgetGroup') != GROUP or extension.get('JournalWidgetGroup') != GROUP or
            not re.fullmatch(r'[a-f0-9]{40}', bundle.get('JournalWidgetBuildSHA', '')) or
            bundle.get('JournalWidgetBuildSHA') != extension.get('JournalWidgetBuildSHA') or
            document(entitlements) != {KEY: [GROUP]}):
        raise SystemExit('Runner/WidgetKit bundle metadata mismatch')
    for key in ('CFBundleShortVersionString', 'CFBundleVersion'):
        if (not bundle.get(key) or bundle[key] != extension.get(key)
                or '$(' in bundle[key]):
            raise SystemExit(f'Runner and WidgetKit differ for {key}')
    for target in (widget, app):
        metadata = document(target / 'Info.plist')
        executable = target / metadata['CFBundleExecutable']
        if not executable.is_file():
            raise SystemExit(f'Missing executable: {target.name}')
        subprocess.run(['/usr/bin/codesign', '--force', '--sign', '-',
                        '--timestamp=none', '--generate-entitlement-der', '--entitlements',
                        str(entitlements), str(target)], check=True)
        requested = subprocess.check_output(
            ['/usr/bin/codesign', '--display', '--entitlements', ':-', str(target)])
        if plistlib.loads(requested).get(KEY) != [GROUP]:
            raise SystemExit(f'App Group entitlement is missing from {target.name}')
    print('WidgetKit extension and shared entitlement metadata verified (not Apple distribution-signed).')


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit('Usage: prepare_ios_archive.py Runner.app JournalWidgetGroups.entitlements')
    prepare(Path(sys.argv[1]), Path(sys.argv[2]))
