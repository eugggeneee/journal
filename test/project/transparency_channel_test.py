"""The iOS accessibility channel survives generated Runner refreshes."""
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[2] / 'scripts/icons/setup_ios.py'
SPEC = spec_from_file_location('setup_ios', SCRIPT)
MODULE = module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class TransparencyChannelTest(unittest.TestCase):
    def test_foreground_registration_is_idempotent(self):
        for registry in ('engineBridge.pluginRegistry', 'self'):
            with self.subTest(registry=registry), TemporaryDirectory() as tmp:
                delegate = Path(tmp) / 'AppDelegate.swift'
                delegate.write_text(
                    'import UIKit\nimport Flutter\n'
                    f'    GeneratedPluginRegistrant.register(with: {registry})\n'
                )
                with patch.object(MODULE, 'RUNNER', tmp):
                    self.assertTrue(MODULE.patch_delegate())
                    first = delegate.read_text()
                    self.assertTrue(MODULE.patch_delegate())
                    self.assertEqual(first, delegate.read_text())
                self.assertEqual(first.count(f'JournalTransparencyChannel.register(with: {registry})'), 1)
                self.assertEqual(first.count('final class JournalTransparencyChannel'), 1)
                self.assertIn('UIAccessibility.isReduceTransparencyEnabled', first)
                self.assertIn('UIAccessibility.reduceTransparencyStatusDidChangeNotification', first)

    def test_upgrade_preserves_generated_tracking_marker_and_app_channels(self):
        registry = 'engineBridge.pluginRegistry'
        marker = '// Journal lesson tracking'
        with TemporaryDirectory() as tmp:
            delegate = Path(tmp) / 'AppDelegate.swift'
            delegate.write_text(
                'import UIKit\nimport Flutter\n'
                f'    GeneratedPluginRegistrant.register(with: {registry})\n'
                f'    AppIconChannel.register(with: {registry})\n'
                f'    LessonTrackingBridge.register({registry}, foreground: true)\n'
                + MODULE.SWIFT + '\n' + marker + '\n// Existing tracking bridge\n'
            )
            with patch.object(MODULE, 'RUNNER', tmp):
                self.assertTrue(MODULE.patch_delegate())
                updated = delegate.read_text()
                self.assertEqual(updated.count('final class AppIconChannel'), 1)
                self.assertIn('final class JournalTransparencyChannel', updated.split(marker)[0])
                self.assertIn('// Existing tracking bridge', updated.split(marker)[1])
                delegate.write_text(updated.split(marker)[0].rstrip() + '\n' + marker + '\n// New bridge\n')
                replaced = delegate.read_text()
                self.assertTrue(MODULE.patch_delegate())
                self.assertEqual(replaced, delegate.read_text())


if __name__ == '__main__':
    unittest.main()
