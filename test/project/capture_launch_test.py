import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts/screenshots'))
import palette_capture as capture


class LaunchGuard(unittest.TestCase):
    def run_script(self, body):
        with tempfile.TemporaryDirectory() as folder:
            log = Path(folder) / 'capture.log'
            try:
                capture.run_capture([sys.executable, '-u', '-c', body], folder, log,
                                    launch_timeout=.2, total_timeout=4)
            finally:
                self.assertIn('Xcode build done', log.read_text())

    def test_stalled(self):
        with self.assertRaises(capture.LaunchTimeout):
            self.run_script("import time; print('Xcode build done'); time.sleep(20)")

    def test_dart_error_is_not_retryable(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.run_script("import time; print('Xcode build done'); "
                            "print('JOURNAL_DART_STARTED'); time.sleep(.4); exit(1)")

    def test_one_new_simulator(self):
        with patch.object(capture, 'capture_once', side_effect=capture.LaunchTimeout) as once:
            with self.assertRaises(capture.LaunchTimeout):
                capture.capture(None, None, [], 'iphone', False)
            self.assertEqual(once.call_count, 2)
