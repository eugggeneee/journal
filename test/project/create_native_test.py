"""The native scaffolding step must preserve the application's lock."""

from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path
import plistlib
import subprocess
from tempfile import TemporaryDirectory
import unittest
from xml.etree import ElementTree
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[2] / 'scripts/project/create_native.py'
SPEC = spec_from_file_location('create_native', SCRIPT)
MODULE = module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class NativeScaffoldingTest(unittest.TestCase):
    def test_notification_setup_survives_regeneration(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            delegate = root / 'ios/Runner/AppDelegate.swift'
            gradle = root / 'android/app/build.gradle.kts'
            manifest = root / 'android/app/src/main/AndroidManifest.xml'
            for path, text in (
                (delegate, 'import UIKit\n    return super.application()'),
                (gradle, '        sourceCompatibility = JavaVersion.VERSION_17\nflutter {\n}'),
                (manifest, '<manifest xmlns:android="http://schemas.android.com/apk/res/android">'
                           '<application></application></manifest>'),
            ):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(text)
            for _ in range(2):
                MODULE.notifications(root, 'android,ios')
            self.assertEqual(1, delegate.read_text().count('UNUserNotificationCenter.current().delegate'))
            self.assertEqual(1, gradle.read_text().count('isCoreLibraryDesugaringEnabled'))
            self.assertEqual(1, gradle.read_text().count('desugar_jdk_libs'))
            xml = ElementTree.parse(manifest)
            self.assertEqual(2, len(xml.findall('application/receiver')))
            for action in ('BOOT_COMPLETED', 'MY_PACKAGE_REPLACED'):
                self.assertEqual(1, manifest.read_text().count('android.intent.action.' + action))
            ElementTree.parse(manifest.parent / 'res/drawable/ic_journal_alert.xml')
            ElementTree.parse(manifest.parent / 'res/raw/journal_keep.xml')

    def test_journal_type_survives_regeneration_without_claiming_external_opens(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            MODULE.backup_document_type(root, 'android')  # No iOS scaffold.
            path = root / 'ios/Runner/Info.plist'
            path.parent.mkdir(parents=True)
            other = {'UTTypeIdentifier': 'example.other', 'UTTypeDescription': 'Other'}
            stale = {'UTTypeIdentifier': 'eugggeneee.journal.backup'}
            path.write_bytes(plistlib.dumps({'CFBundleName': 'Runner',
                                            'UTExportedTypeDeclarations': [other, stale]}))
            MODULE.backup_document_type(root, 'ios')
            first = path.read_bytes()
            MODULE.backup_document_type(root, 'android,ios')
            self.assertEqual(first, path.read_bytes())
            info = plistlib.loads(first)
            self.assertNotIn('CFBundleDocumentTypes', info)
            self.assertEqual(info['CFBundleName'], 'Runner')
            preserved, backup = info['UTExportedTypeDeclarations']
            self.assertEqual(preserved, other)
            self.assertEqual(backup['UTTypeIdentifier'], 'eugggeneee.journal.backup')
            self.assertEqual(set(backup['UTTypeConformsTo']), {'public.data', 'public.content'})
            self.assertEqual(backup['UTTypeTagSpecification'], {
                'public.filename-extension': ['journal'],
                'public.mime-type': 'application/vnd.eugggeneee.journal',
            })

    def test_launch_surface_matches_both_native_appearances(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            res = root / 'android/app/src/main/res'
            for name in ('values', 'values-night'):
                folder = res / name
                folder.mkdir(parents=True)
                (folder / 'styles.xml').write_text(
                    '<resources><style name="LaunchTheme"><item name="android:windowBackground">old</item></style>'
                    '<style name="NormalTheme"/></resources>')
            storyboard = root / 'ios/Runner/Base.lproj/LaunchScreen.storyboard'
            storyboard.parent.mkdir(parents=True)
            storyboard.write_text('<document><dependencies/><scenes><scene><objects><viewController>'
                                  '<view><subviews><imageView image="LaunchImage" id="old"/></subviews>'
                                  '<color key="backgroundColor" red="1"/><constraints><constraint firstItem="old"/>'
                                  '</constraints></view></viewController></objects></scene></scenes>'
                                  '<resources><image name="LaunchImage"/></resources></document>')
            MODULE.launch_appearance(root, 'android,ios')
            first = {p.relative_to(root): p.read_bytes() for p in root.rglob('*') if p.is_file()}
            MODULE.launch_appearance(root, 'android,ios')
            self.assertEqual(first, {p.relative_to(root): p.read_bytes() for p in root.rglob('*') if p.is_file()})
            for name, expected in (('values', '#FBF8FF'), ('values-night', '#121318')):
                self.assertEqual(ElementTree.parse(res / name / 'journal_launch_colors.xml').find('color').text, expected)
                styles = ElementTree.parse(res / name / 'styles.xml')
                for style in styles.findall('style'):
                    self.assertEqual(style.find("item[@name='android:windowBackground']").text, '@color/journal_launch_surface')
                v31 = ElementTree.parse(res / (name + '-v31') / 'styles.xml')
                self.assertEqual(v31.find("style[@name='LaunchTheme']/item[@name='android:windowSplashScreenBackground']").text, '@color/journal_launch_surface')
            xml = ElementTree.parse(storyboard)
            self.assertEqual(xml.find('.//view/color').get('name'), 'JournalLaunchSurface')
            self.assertIsNone(xml.find('.//imageView'))
            self.assertIsNone(xml.find('.//constraint'))
            self.assertEqual(len(xml.findall('.//namedColor')), 1)

    def test_keep_project_lock_on_success_and_failure(self):
        for fail in (False, True):
            with self.subTest(fail=fail), TemporaryDirectory() as tmp:
                root = Path(tmp)
                lock = root / 'pubspec.lock'
                lock.write_bytes(b'journal lock\n')

                def scaffold(args, *, cwd, check):
                    self.assertIn('--no-pub', args)
                    self.assertIn('--platforms=ios', args)
                    self.assertEqual(root, cwd)
                    self.assertTrue(check)
                    lock.write_bytes(b'flutter SDK seed\n')
                    if fail:
                        raise subprocess.CalledProcessError(1, args)

                with patch.object(MODULE.subprocess, 'run', side_effect=scaffold):
                    if fail:
                        with self.assertRaises(subprocess.CalledProcessError):
                            MODULE.create_native(root, 'ios')
                    else:
                        MODULE.create_native(root, 'ios')
                self.assertEqual(b'journal lock\n', lock.read_bytes())


if __name__ == '__main__':
    unittest.main()
