import os
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import patch


class WidgetBridgeTest(unittest.TestCase):
    def test_both_engines_share_the_bridge_after_clean_generation_and_rerun(self):
        widgets = Path(__file__).resolve().parents[2] / 'scripts/widgets'
        with patch.object(sys, 'path', [os.fspath(widgets), *sys.path]):
            import install
            import project
        with tempfile.TemporaryDirectory() as tmp, patch.object(install, 'ROOT', Path(tmp)):
            runner = Path(tmp) / 'ios/Runner'
            runner.mkdir(parents=True)
            (runner/'Info.plist').write_bytes(plistlib.dumps({}))
            delegate = runner/'AppDelegate.swift'
            delegate.write_text('    return super.application(application)\n'
                                '    AppIconChannel.register(with: engineBridge.pluginRegistry)\n')
            import shutil
            fonts = Path(tmp) / 'assets/fonts'
            fonts.mkdir(parents=True)
            for name in ('JournalTimerDigits-Regular.ttf', 'RobotoFlex.ttf'):
                shutil.copy(widgets.parents[1] / 'assets/fonts' / name, fonts / name)
            with patch.object(project, 'embed'):
                for _ in range(2):
                    install.ios()
                    swift = delegate.read_text()
                    self.assertEqual(
                        swift.count('WidgetBridge.register(engineBridge.pluginRegistry, foreground: true)'), 1,
                    )
                    self.assertEqual(swift.count('invokeMethod("routeAvailable", arguments: nil)'), 1)
                    self.assertNotIn('WidgetBridge.register(registry, foreground: true)', swift)
                    self.assertEqual(swift.count('WidgetBridge.register(registry)'), 1)
                    self.assertEqual(swift.count('WorkmanagerPlugin.registerPeriodicTask('), 1)
                    info = plistlib.loads((runner/'Info.plist').read_bytes())
                    self.assertEqual(info['BGTaskSchedulerPermittedIdentifiers'], ['eugggeneee.journal.schedule'])
                    self.assertEqual(info['UIBackgroundModes'], ['fetch'])

    def test_android_foreground_intent_notifies_after_storing_route_once(self):
        widgets = Path(__file__).resolve().parents[2] / 'scripts/widgets'
        source = widgets.parents[1]
        with patch.object(sys, 'path', [os.fspath(widgets), *sys.path]):
            import install
        with tempfile.TemporaryDirectory() as tmp, patch.object(install, 'ROOT', Path(tmp)):
            import shutil
            root = Path(tmp)
            main = root / 'android/app/src/main'
            activity = main / 'kotlin/eugggeneee/journal/MainActivity.kt'
            activity.parent.mkdir(parents=True)
            (main / 'res').mkdir()
            (root / 'android/app/build.gradle.kts').write_text('plugins {}\n')
            activity.write_text(
                'class MainActivity : FlutterActivity() {\n'
                '    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {\n'
                '        super.configureFlutterEngine(flutterEngine)\n'
                '    }\n'
                '}\n',
            )
            (main / 'AndroidManifest.xml').write_text(
                '<manifest><application android:name="${applicationName}"></application></manifest>',
            )
            fonts = root / 'assets/fonts'
            fonts.mkdir(parents=True)
            for name in ('JournalTimerDigits-Regular.ttf', 'RobotoFlex.ttf'):
                shutil.copy(source / 'assets/fonts' / name, fonts / name)
            for _ in range(2):
                install.android()
                kotlin = activity.read_text()
                self.assertEqual(kotlin.count('Widgets.notifyRoute(flutterEngine, intent)'), 1)
                self.assertEqual(kotlin.count('Widgets.bind(this, flutterEngine)'), 1)
                self.assertLess(kotlin.index('setIntent(intent)'), kotlin.index('Widgets.notifyRoute'))
                generated = (activity.parent / 'Widgets.kt').read_text()
                self.assertIn('invokeMethod("routeAvailable", null)', generated)
                self.assertIn('activity.intent?.removeExtra(route)', generated)
