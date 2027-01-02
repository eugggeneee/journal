"""The former integration's four Android stores must be retired on upgrade.

This is a source contract, not emulator evidence. A native test can separately
seed these exact files in a disposable baseline installation.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]


class TrackingLegacyCleanupTests(unittest.TestCase):
    def test_only_the_retired_separate_stores_are_deleted(self):
        source = (ROOT / 'scripts/tracking/android/LessonTrackingApplication.java').read_text()
        activation = source.split('public void onCreate() {', 1)[1].split(
            '@Override public void refreshActiveLesson', 1)[0]
        self.assertIn('super.onCreate();', activation)
        self.assertIn('LessonTracking.QUEUE.execute(', activation)
        allowlist = re.search(r'for \(String legacy : new String\[\]\{([^}]+)\}\)', activation)
        self.assertIsNotNone(allowlist)
        self.assertEqual(re.findall(r'"([^"]+)"', allowlist.group(1)), [
            'journal.widgets.v2', 'journal.widgets.v2.refresh',
            'journal.widgets', 'journal.widgets.refresh',
        ])
        self.assertEqual(source.count('deleteSharedPreferences('), 1)
        self.assertIn('try { deleteSharedPreferences(legacy); }', activation)
        self.assertIn('catch (RuntimeException unavailable)', activation)
        for forbidden in ('getSharedPreferences(', '.getAll(', '.clear(', 'FlutterSharedPreferences',
                          'journal.tracking.session', 'deleteFile('):
            self.assertNotIn(forbidden, activation)

    def test_generated_application_registers_the_cleanup(self):
        generator = (ROOT / 'scripts/icons/setup_android.py').read_text()
        self.assertIn("'LessonTrackingApplication.java'", generator)
        self.assertIn('android:name=".LessonTrackingApplication"', generator)


if __name__ == '__main__':
    unittest.main()
