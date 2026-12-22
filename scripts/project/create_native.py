"""Generate Flutter platform scaffolding without replacing Journal's dependency lock."""

import argparse
import plistlib
from pathlib import Path
import subprocess


ROOT = Path(__file__).resolve().parents[2]


def insert_once(path, anchor, text):
    source = path.read_text(encoding='utf-8')
    if text in source:
        return
    if anchor not in source:
        raise RuntimeError(f'Не удалось настроить уведомления в {path}')
    path.write_text(source.replace(anchor, text + anchor, 1), encoding='utf-8')


def notifications(root: Path, platforms: str) -> None:
    if 'ios' in platforms:
        delegate = root / 'ios/Runner/AppDelegate.swift'
        insert_once(delegate, 'import UIKit', 'import UserNotifications\n')
        insert_once(delegate, '    return super.application(',
                    '    UNUserNotificationCenter.current().delegate = self\n')
    if 'android' not in platforms:
        return
    app = root / 'android/app'
    gradle = app / 'build.gradle.kts'
    insert_once(gradle, '        sourceCompatibility =',
                '        isCoreLibraryDesugaringEnabled = true\n')
    insert_once(gradle, 'flutter {', '''dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

''')
    main = app / 'src/main'
    manifest = main / 'AndroidManifest.xml'
    insert_once(manifest, '<application', '''<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/>
    ''')
    insert_once(manifest, '</application>', '''    <receiver android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"/>
        <receiver android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
    ''')
    # Имя значка передаётся из Dart, поэтому сокращение ресурсов его не видит.
    res = main / 'res'
    for folder in ('drawable', 'raw'):
        (res / folder).mkdir(parents=True, exist_ok=True)
    (res / 'raw/journal_keep.xml').write_text(
        '<resources xmlns:tools="http://schemas.android.com/tools" tools:keep="@drawable/ic_journal_alert"/>\n')
    (res / 'drawable/ic_journal_alert.xml').write_text('''<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp" android:height="24dp" android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#FFFFFFFF" android:pathData="M12,2a2,2 0,0 1,2 2v0.35C17,5.2 19,8 19,11v4l2,3v1H3v-1l2,-3v-4c0,-3 2,-5.8 5,-6.65V4a2,2 0,0 1,2 -2M9.5,20a2.5,2.5 0,0 0,5 0Z"/>
</vector>
''')


def backup_document_type(root: Path, platforms: str) -> None:
    """Describe our file in iOS Files without registering an Open In handler."""
    if 'ios' not in platforms.split(','):
        return
    path = root / 'ios/Runner/Info.plist'
    info = plistlib.loads(path.read_bytes())
    identifier = 'eugggeneee.journal.backup'
    declaration = {
        'UTTypeIdentifier': identifier,
        'UTTypeDescription': 'Резервная копия Journal',
        'UTTypeConformsTo': ['public.data', 'public.content'],
        'UTTypeTagSpecification': {
            'public.filename-extension': ['journal'],
            'public.mime-type': 'application/vnd.eugggeneee.journal',
        },
    }
    existing = info.get('UTExportedTypeDeclarations', [])
    declarations = [item for item in existing if item.get('UTTypeIdentifier') != identifier]
    declarations.append(declaration)
    if existing != declarations:
        info['UTExportedTypeDeclarations'] = declarations
        path.write_bytes(plistlib.dumps(info, sort_keys=False))


def create_native(root: Path, platforms: str) -> None:
    lock = root / 'pubspec.lock'
    original = lock.read_bytes()
    try:
        subprocess.run(
            ['flutter', 'create', '--no-pub', f'--platforms={platforms}',
             '--org', 'eugggeneee', '--project-name', 'journal', '.'],
            cwd=root,
            check=True,
        )
    finally:
        # Flutter 3.50 replaces this file with an SDK-only seed even with --no-pub.
        if not lock.exists() or lock.read_bytes() != original:
            lock.write_bytes(original)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--platforms', choices=('android', 'ios', 'android,ios'),
                        default='android,ios')
    platforms = parser.parse_args().platforms
    create_native(ROOT, platforms)
    notifications(ROOT, platforms)
    backup_document_type(ROOT, platforms)
