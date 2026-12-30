"""Host-only unit fixtures: never accepted as native review evidence."""
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/video'))
import motion_review as review


class MotionReviewTest(unittest.TestCase):
    def test_only_enabled_launcher_alias_from_live_query(self):
        adb = ['adb', '-s', 'emulator-5554']
        for alias in ['eugggeneee.journal/.Icon_default',
                      'eugggeneee.journal/eugggeneee.journal.Icon_dark']:
            with self.subTest(alias=alias):
                query = Mock(return_value=alias)
                launch = review.launcher_command(adb, query)
                query.assert_called_once_with(*adb, 'shell', 'cmd', 'package',
                    'query-activities', '--components', '--query-flags', '0',
                    '--user', 'current', '-a', review.MAIN, '-c', review.LAUNCHER,
                    '-p', review.PACKAGE_ID)
                self.assertEqual(launch[-2:], ['-n', alias])
                self.assertIn('0x10200000', launch)
        for output in ['', 'No activities found', 'other/.Icon_default',
                       'eugggeneee.journal/.MainActivity',
                       'eugggeneee.journal/.Icon_default\neugggeneee.journal/.Icon_dark',
                       'eugggeneee.journal/.Icon_default; command']:
            with self.subTest(output=output), self.assertRaises(ValueError):
                review.launcher_command(adb, Mock(return_value=output))

    def test_launch_command_does_not_hide_failure(self):
        cmd = ['simctl', 'launch', 'unit-fixture']
        with patch.object(review.subprocess, 'run', return_value=subprocess.CompletedProcess(cmd, 0, 'unit: 42\n', '')) as run:
            self.assertEqual(review.launch_status(cmd, 210), 'unit: 42')
            run.assert_called_once_with(cmd, capture_output=True, text=True, timeout=210)
        with patch.object(review.subprocess, 'run', return_value=subprocess.CompletedProcess(cmd, 1, 'Unable to resolve', 'stderr')):
            with self.assertRaisesRegex(RuntimeError, 'Unable to resolve.*stderr'):
                review.launch_status(cmd, 90)
        with patch.object(review.subprocess, 'run', side_effect=subprocess.TimeoutExpired(cmd, 210)):
            with self.assertRaises(subprocess.TimeoutExpired):
                review.launch_status(cmd, 210)

    def test_fixture_reports_both_phases_and_full_derived_metrics(self):
        for changed in (False, True):
            scenes = review.expected(changed)
            self.assertEqual(len(scenes), 20 if changed else 18)
            self.assertEqual(len(scenes), len(set(scenes)))
        samples = {'a': {'frameTimingsUs': [[1, 1500, 2000, 4000], [2, 17000, 3000, 20000]]}}
        self.assertEqual(review.summarize(samples)['overBudget'], {'16667': 1, '8333': 1})
        with self.assertRaises(ValueError):
            review.summarize({'a': {'frameTimingsUs': []}})


if __name__ == '__main__':
    unittest.main()
