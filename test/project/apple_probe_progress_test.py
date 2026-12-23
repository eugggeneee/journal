"""Supervisor-only fixtures: these temp files are never counted as native UI output."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location('apple_job',ROOT/'scripts/acceptance/apple_job.py')
job=importlib.util.module_from_spec(spec);spec.loader.exec_module(job)

class AppleProbeProgress(unittest.TestCase):
    def test_partial_survives_failure_and_no_pass_is_fabricated(self):
        with tempfile.TemporaryDirectory() as td:
            a,b=Path(td)/'sim',Path(td)/'out';a.mkdir()
            (a/'case.png').write_bytes(b'atomic-file-copy-unit-test')
            (a/'failed.txt').write_text('deliberate test failure')
            (a/'rows.json').write_text(json.dumps([{'id':'case'}]))
            with self.assertRaisesRegex(SystemExit,'deliberate test failure'):
                job.sync_progress(a,b,1,1)
            self.assertEqual((b/'case.png').read_bytes(),(a/'case.png').read_bytes())
            self.assertFalse((b/'done.txt').exists())
            self.assertFalse((b/'manifest.json').exists())
    def test_finished_report_copied(self):
        with tempfile.TemporaryDirectory() as td:
            a,b=Path(td)/'sim',Path(td)/'out';a.mkdir()
            (a/'done.txt').write_text('ok');(a/'rows.json').write_text('[]')
            job.sync_progress(a,b,1,1)
            self.assertEqual((b/'done.txt').read_text(),'ok')
    def test_deadline_is_enforced(self):
        import sys
        self.assertEqual(job.bounded(2,[sys.executable,'-c','pass']),0)
        self.assertEqual(job.bounded(1,[sys.executable,'-c','import time;time.sleep(20)']),124)

if __name__=='__main__':unittest.main()
