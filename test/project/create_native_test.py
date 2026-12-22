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
