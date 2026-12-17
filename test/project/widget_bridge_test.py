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
            with patch.object(install, 'resources'), patch.object(project, 'embed'):
                for _ in range(2):
                    install.ios()
                    swift = delegate.read_text()
                    self.assertEqual(swift.count('WidgetBridge.register(engineBridge.pluginRegistry)'), 1)
                    self.assertEqual(swift.count('WidgetBridge.register(registry)'), 1)
                    self.assertEqual(swift.count('WorkmanagerPlugin.registerPeriodicTask('), 1)
                    info = plistlib.loads((runner/'Info.plist').read_bytes())
                    self.assertEqual(info['BGTaskSchedulerPermittedIdentifiers'], ['eugggeneee.journal.schedule'])
                    self.assertEqual(info['UIBackgroundModes'], ['fetch'])
