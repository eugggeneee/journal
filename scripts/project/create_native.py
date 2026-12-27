"""Generate Flutter platform scaffolding without replacing Journal's dependency lock."""

import argparse
import json
import plistlib
from pathlib import Path
from xml.etree import ElementTree as ET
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


def launch_appearance(root: Path, platforms: str) -> None:
    """Match the native first surface to Journal; no timed splash hold."""
    light, dark = '#FBF8FF', '#121318'
    if 'android' in platforms:
        res = root / 'android/app/src/main/res'
        for folder, color in [('values', light), ('values-night', dark)]:
            directory = res / folder
            directory.mkdir(parents=True, exist_ok=True)
            (directory / 'journal_launch_colors.xml').write_text(
                '<resources><color name="journal_launch_surface">'
                + color + '</color></resources>\n', encoding='utf-8')
            styles = directory / 'styles.xml'
            tree = ET.parse(styles)
            for style in tree.getroot().findall('style'):
                if style.get('name') not in ('LaunchTheme', 'NormalTheme'):
                    continue
                item = next((v for v in style.findall('item')
                             if v.get('name') == 'android:windowBackground'), None)
                if item is None:
                    item = ET.SubElement(style, 'item', {'name': 'android:windowBackground'})
                item.text = '@color/journal_launch_surface'
            tree.write(styles, encoding='utf-8', xml_declaration=True)
            # Android 12+ uses the OS splash system before the activity draws.
            v31 = res / ('values-v31' if folder == 'values' else 'values-night-v31')
            v31.mkdir(exist_ok=True)
            launch = next(style for style in tree.getroot().findall('style')
                          if style.get('name') == 'LaunchTheme')
            launch_item = next((v for v in launch.findall('item')
                                if v.get('name') == 'android:windowSplashScreenBackground'), None)
            if launch_item is None:
                launch_item = ET.SubElement(launch, 'item', {'name': 'android:windowSplashScreenBackground'})
            launch_item.text = '@color/journal_launch_surface'
            tree.write(v31 / 'styles.xml', encoding='utf-8', xml_declaration=True)
        for folder in ('drawable', 'drawable-v21'):
            image = res / folder / 'launch_background.xml'
            image.parent.mkdir(parents=True, exist_ok=True)
            image.write_text(
                '<layer-list xmlns:android="http://schemas.android.com/apk/res/android">'
                '<item android:drawable="@color/journal_launch_surface"/>'
                '</layer-list>\n', encoding='utf-8')

    if 'ios' in platforms:
        runner = root / 'ios/Runner'
        asset = runner / 'Assets.xcassets/JournalLaunchSurface.colorset'
        asset.mkdir(parents=True, exist_ok=True)

        def components(color):
            return {k: f'{int(color[1 + i * 2:3 + i * 2], 16) / 255:.6f}'
                    for i, k in enumerate(('red', 'green', 'blue'))} | {'alpha': '1.000000'}

        def entry(color):
            return {'idiom': 'universal', 'color': {
                'color-space': 'srgb', 'components': components(color)}}

        variants = [entry(light), entry(dark) | {
            'appearances': [{'appearance': 'luminosity', 'value': 'dark'}]}]
        (asset / 'Contents.json').write_text(json.dumps({
            'colors': variants, 'info': {'author': 'xcode', 'version': 1}}, indent=2)
            + '\n', encoding='utf-8')
        storyboard = runner / 'Base.lproj/LaunchScreen.storyboard'
        tree = ET.parse(storyboard)
        doc = tree.getroot()
        for view in doc.findall('.//viewController/view'):
            background = next((color for color in view.findall('color')
                               if color.get('key') == 'backgroundColor'), None)
            if background is not None:
                background.attrib.clear()
                background.attrib.update({'key': 'backgroundColor', 'name': 'JournalLaunchSurface'})
            else:
                constraints = view.find('constraints')
                offset = list(view).index(constraints) if constraints is not None else len(view)
                view.insert(offset, ET.Element('color', {'key': 'backgroundColor', 'name': 'JournalLaunchSurface'}))
            # The generated Flutter launch image is an empty placeholder.
            # Do not keep a bright rectangle in front of the dark background.
            subviews = view.find('subviews')
            if subviews is not None:
                removed = {element.get('id') for element in list(subviews)
                           if element.tag == 'imageView' and element.get('image') == 'LaunchImage'}
                for element in list(subviews):
                    if element.get('id') in removed:
                        subviews.remove(element)
                constraints = view.find('constraints')
                if constraints is not None:
                    for constraint in list(constraints):
                        if constraint.get('firstItem') in removed or constraint.get('secondItem') in removed:
                            constraints.remove(constraint)
        resources = doc.find('resources')
        if resources is None:
            resources = ET.SubElement(doc, 'resources')
        for resource in list(resources):
            if resource.get('name') in ('LaunchImage', 'JournalLaunchSurface'):
                resources.remove(resource)
        named = ET.SubElement(resources, 'namedColor', {'name': 'JournalLaunchSurface'})
        ET.SubElement(named, 'color', components(light) | {'colorSpace': 'custom', 'customColorSpace': 'sRGB'})
        deps = doc.find('dependencies')
        if deps is not None and not any(cap.get('name') == 'Named colors' for cap in deps.findall('capability')):
            ET.SubElement(deps, 'capability', {'name': 'Named colors', 'minToolsVersion': '9.0'})
        tree.write(storyboard, encoding='utf-8', xml_declaration=True)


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
    launch_appearance(ROOT, platforms)
