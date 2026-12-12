import importlib.util
import plistlib
import re
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[2] / 'scripts/widgets'


def module(name):
    target = importlib.util.spec_from_file_location(name, SCRIPTS / f'{name}.py')
    content = importlib.util.module_from_spec(target)
    target.loader.exec_module(content)
    return content


class WidgetKitProjectTest(unittest.TestCase):
    def test_flutter_scene_and_legacy_templates_are_idempotent(self):
        for implicit in (False, True):
            with self.subTest(implicit=implicit), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                runner = root / 'ios/Runner'
                runner.mkdir(parents=True)
                info = runner / 'Info.plist'
                info.write_bytes(plistlib.dumps({'CFBundleURLTypes': [
                    {'CFBundleURLSchemes': ['external-test']}
                ]}))
                app = runner / 'AppDelegate.swift'
                app.write_text('import Flutter\n@objc class AppDelegate: FlutterAppDelegate {\n'
                               '  func fileTemplate() {\n    GeneratedPluginRegistrant.register(with: '
                               + ('engineBridge.pluginRegistry' if implicit else 'self') + ')\n  }\n}\n')
                scene = runner / 'SceneDelegate.swift'
                if implicit:
                    scene.write_text('import Flutter\nclass SceneDelegate: FlutterSceneDelegate {\n}\n')
                setup = module('setup_ios')
                setup.install_sources(root)
                old = (app.read_bytes(), info.read_bytes())
                setup.install_sources(root)
                self.assertEqual(old, (app.read_bytes(), info.read_bytes()))
                self.assertEqual(app.read_text().count('JournalWidgetBridge.register'), 1)
                self.assertEqual(app.read_text().count('override func application'), 1)
                self.assertEqual(plistlib.loads(info.read_bytes())['CFBundleURLTypes'][-1]
                                 ['CFBundleURLSchemes'], ['journal-widget'])
                group = root / 'ios/JournalWidgets/JournalWidgetGroups.entitlements'
                self.assertEqual(plistlib.loads(group.read_bytes()),
                                 {'com.apple.security.application-groups': [setup.GROUP]})
                if implicit:
                    self.assertEqual(scene.read_text().count('willConnectTo session'), 1)
                    self.assertEqual(scene.read_text().count('openURLContexts contexts'), 1)

    def test_native_iphone_matrix_covers_exact_swift_catalog_without_ipad_claim(self):
        capture = module('capture_ios')
        rows = capture.matrix()
        self.assertEqual(len(rows), 77)
        self.assertEqual(len({capture.key(row) for row in rows}), 77)
        self.assertEqual(sum(row['screen'] == 'home' for row in rows), 66)
        self.assertEqual(sum(row['screen'] == 'lock' for row in rows), 11)
        swift = (SCRIPTS / 'ios/JournalWidgets.swift').read_text()
        self.assertEqual(set(re.findall(r'JournalNativeWidget\(kind: \.(\w+)\)', swift)),
                         set(capture.HOME) | set(capture.LOCK))
        lock = swift.split('private struct JournalLockWidget: View')[1].split('private struct JournalNativeWidget')[0]
        self.assertNotRegex(lock, r'\.(subject|teacher|room|tasks|grades|allowance)\b')
        self.assertIn('AccessoryWidgetBackground', lock)
