import runpy
import unittest
from pathlib import Path


class CheckReportTest(unittest.TestCase):
    def test_two_days_share_a_slot_and_manual_requests_are_excluded(self):
        module = runpy.run_path(str(Path(__file__).resolve().parents[2] / 'scripts/project/check_report.py'))
        probe = dict(at=7*3600000, lag=0, automatic=1, elapsed=75, background=1, status='Актуально')
        data = module['summarize']({
            'platform': 'ios',
            'checks': [probe, dict(probe, elapsed=125), dict(probe, automatic=0, at=8*3600000)],
            'events': [dict(detected=100, requested=113), dict(detected=200, requested=None)]
        })
        self.assertEqual(data['empty_slots_on_observed_days'], {'1970-01-01': 19})
        self.assertEqual(data['background']['verified_document'], dict(n=2, median_ms=100, p95_ms=125))
        self.assertEqual(data['event_to_callback']['n'], 1)
        self.assertIsNone(data['foreground']['verified_document'])
