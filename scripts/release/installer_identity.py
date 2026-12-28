"""Check the metadata inside final signed/resignable binaries, not their filenames."""
import argparse
from pathlib import Path
import plistlib
import re
import subprocess
import zipfile

if __package__:
    from .verify_group import verify_journal_group
else:
    from verify_group import verify_journal_group


def apk(badging, version, build):
    result = re.search(r"^package: name='([^']+)' versionCode='([^']+)' versionName='([^']+)'", badging, flags=re.M)
    if not result or result.groups() != ('eugggeneee.journal', build, version):
        raise ValueError('Signed APK has the wrong package, versionName or versionCode')


def ipa(path, version, build):
    roots = {'Payload/Runner.app/': ('eugggeneee.journal', 'Runner'),
             'Payload/Runner.app/PlugIns/JournalWidgets.appex/': ('eugggeneee.journal.widgets', 'JournalWidgets')}
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        if len(set(names)) != len(names) or archive.testzip() is not None:
            raise ValueError('IPA contains duplicate or corrupt entries')
        extension_plists = {n for n in names if re.fullmatch(r'Payload/[^/]+\.app/PlugIns/[^/]+\.appex/Info\.plist', n)}
        if extension_plists != {'Payload/Runner.app/PlugIns/JournalWidgets.appex/Info.plist'}:
            raise ValueError('Unexpected embedded extensions')
        for root, (bundle_id, executable) in roots.items():
            info = plistlib.loads(archive.read(root + 'Info.plist'))
            if (info['CFBundleIdentifier'], info['CFBundleExecutable'],
                    info['CFBundleShortVersionString'], str(info['CFBundleVersion'])) != (bundle_id, executable, version, build):
                raise ValueError('IPA target identity differs: ' + root)
            if archive.getinfo(root + executable).file_size <= 0:
                raise ValueError('Empty IPA executable')
            # The final ZIP bytes are the installer sent to AltStore. The
            # earlier codesign/Swift checks operate on pre-ZIP bundle files.
            # Both archived arm64 targets must still request the exact same
            # group in their XML and DER signature slots.
            try:
                verify_journal_group(archive.read(root + executable))
            except ValueError as error:
                raise ValueError('IPA App Group differs: ' + root) from error
            if executable == 'Runner':
                types = info.get('UTExportedTypeDeclarations', [])
                if not any(t.get('UTTypeIdentifier') == 'eugggeneee.journal.backup' and
                           'journal' in t.get('UTTypeTagSpecification', {}).get('public.filename-extension', [])
                           for t in types):
                    raise ValueError('Missing .journal document type')
            elif info.get('NSExtension', {}).get('NSExtensionPointIdentifier') != 'com.apple.widgetkit-extension':
                raise ValueError('Missing WidgetKit extension point')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('file', type=Path)
    parser.add_argument('--version', required=True)
    parser.add_argument('--build', required=True)
    parser.add_argument('--aapt', help='Android SDK aapt from the same build tools as apksigner')
    args = parser.parse_args()
    if args.file.suffix == '.ipa':
        ipa(args.file, args.version, args.build)
        print('Packed Runner and JournalWidgets XML + DER App Group verified')
    elif args.file.suffix == '.apk' and args.aapt:
        output = subprocess.check_output([args.aapt, 'dump', 'badging', args.file], text=True)
        apk(output, args.version, args.build)
    else:
        parser.error('Expected an IPA or an APK with --aapt')


if __name__ == '__main__':
    main()
