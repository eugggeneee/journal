"""Check the metadata inside final signed/resignable binaries, not their filenames."""
import argparse
from pathlib import Path
import plistlib
import re
import subprocess
import zipfile

if __package__:
    from .resignable import inspect as verify_resignable
else:
    from resignable import inspect as verify_resignable


def apk(badging, version, build):
    result = re.search(r"^package: name='([^']+)' versionCode='([^']+)' versionName='([^']+)'", badging, flags=re.M)
    if not result or result.groups() != ('eugggeneee.journal', build, version):
        raise ValueError('Signed APK has the wrong package, versionName or versionCode')


def android_components(tree):
    """Check the final merged manifest read by PackageManager, not source templates."""
    names = re.findall(r'A: android:name\([^)]*\)="([^"]+)"', tree)
    if any(n.startswith('android.appwidget.') for n in names):
        raise ValueError('Unexpected home-screen registration in final APK')
    required = {'android.permission.POST_NOTIFICATIONS','android.permission.POST_PROMOTED_NOTIFICATIONS',
                'eugggeneee.journal.LessonTrackingEvents',
                'com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver',
                'com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver'}
    if not required.issubset(names):
        raise ValueError('Missing tracking or scheduled notification registration')
    receivers = []
    applications = []
    attrs = None
    for line in tree.splitlines():
        element = re.match(r'^\s*E: (\S+)', line)
        if element:
            kind = element.group(1)
            attrs = [] if kind in ('application','receiver') else None
            if kind == 'application': applications.append(attrs)
            if kind == 'receiver': receivers.append(attrs)
        elif attrs is not None:
            attrs.append(line)
    if len(applications) != 1 or re.findall(
            r'A: android:name\([^)]*\)="([^"]+)"','\n'.join(applications[0])) != ['eugggeneee.journal.LessonTrackingApplication']:
        raise ValueError('Missing application-scoped tracking and migration host')
    handlers = ['\n'.join(x) for x in receivers if any('"eugggeneee.journal.LessonTrackingEvents"' in l for l in x)]
    if (len(handlers) != 1 or not re.search(
            r'A: android:exported\([^)]*\)=\(type 0x12\)0x0(?:\s|$)', handlers[0])):
        raise ValueError('Tracking receiver must be private')


def ipa(path, version, build):
    roots = {'Payload/Runner.app/': ('eugggeneee.journal', 'Runner'),
             'Payload/Runner.app/PlugIns/JournalTracking.appex/': ('eugggeneee.journal.tracking', 'JournalTracking')}
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        if len(set(names)) != len(names) or archive.testzip() is not None:
            raise ValueError('IPA contains duplicate or corrupt entries')
        if any(name.endswith('/embedded.mobileprovision') for name in names):
            raise ValueError('Unexpected embedded provisioning profile')
        bundles = {n.split('/')[1] for n in names if n.startswith('Payload/') and len(n.split('/')) > 2}
        if bundles != {'Runner.app'}:
            raise ValueError('Expected exactly one app in Payload')
        extension_bundles = {n.split('/')[3] for n in names if n.startswith('Payload/Runner.app/PlugIns/')
                             and len(n.split('/')) > 4}
        if extension_bundles != {'JournalTracking.appex'}:
            raise ValueError('Unexpected embedded plug-ins')
        extension_plists = {n for n in names if re.fullmatch(r'Payload/[^/]+\.app/PlugIns/[^/]+\.appex/Info\.plist', n)}
        if extension_plists != {'Payload/Runner.app/PlugIns/JournalTracking.appex/Info.plist'}:
            raise ValueError('Unexpected embedded extensions')
        for root, (bundle_id, executable) in roots.items():
            info = plistlib.loads(archive.read(root + 'Info.plist'))
            if (info['CFBundleIdentifier'], info['CFBundleExecutable'],
                    info['CFBundleShortVersionString'], str(info['CFBundleVersion'])) != (bundle_id, executable, version, build):
                raise ValueError('IPA target identity differs: ' + root)
            if archive.getinfo(root + executable).file_size <= 0:
                raise ValueError('Empty IPA executable')
            verify_resignable(archive.read(root + executable))
            if executable == 'Runner':
                if info.get('NSSupportsLiveActivities') is not True:
                    raise ValueError('Live Activities not enabled in Runner')
                types = info.get('UTExportedTypeDeclarations', [])
                if not any(t.get('UTTypeIdentifier') == 'eugggeneee.journal.backup' and
                           'journal' in t.get('UTTypeTagSpecification', {}).get('public.filename-extension', [])
                           for t in types):
                    raise ValueError('Missing .journal document type')
            elif info.get('NSExtension', {}).get('NSExtensionPointIdentifier') != 'com.apple.widgetkit-extension':
                raise ValueError('Missing Live Activity extension point')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('file', type=Path)
    parser.add_argument('--version', required=True)
    parser.add_argument('--build', required=True)
    parser.add_argument('--aapt', help='Android SDK aapt from the same build tools as apksigner')
    args = parser.parse_args()
    if args.file.suffix == '.ipa':
        ipa(args.file, args.version, args.build)
        print('Packed Runner and JournalTracking ad-hoc installation identities verified')
    elif args.file.suffix == '.apk' and args.aapt:
        output = subprocess.check_output([args.aapt, 'dump', 'badging', args.file], text=True)
        apk(output, args.version, args.build)
        android_components(subprocess.check_output([args.aapt,'dump','xmltree',args.file,'AndroidManifest.xml'],text=True))
    else:
        parser.error('Expected an IPA or an APK with --aapt')


if __name__ == '__main__':
    main()
