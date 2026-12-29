"""Read-only successful-job proof; no historical capture import or archive writer."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts" / "project"))
import penpot_current_gate as gate


class NativeReceiptTest(unittest.TestCase):
    def test_requires_exact_completed_job_and_all_successful_steps(self):
        job = {"name": "Native", "id": 42, "status": "completed", "conclusion": "success",
               "steps": [{"name": "Verify", "conclusion": "success"}]}
        self.assertEqual(gate.successful_job([job], "Native", ("Verify",)), 42)
        with self.assertRaisesRegex(ValueError, "Missing or duplicate"):
            gate.successful_job([job, job], "Native", ("Verify",))
        with self.assertRaisesRegex(ValueError, "Unsuccessful"):
            gate.successful_job([dict(job, conclusion="failure")], "Native", ("Verify",))
        with self.assertRaisesRegex(ValueError, "Required step not proven"):
            gate.successful_job([dict(job, steps=[])], "Native", ("Verify",))
        with self.assertRaisesRegex(ValueError, "Required step not proven"):
            gate.successful_job([dict(job, steps=[{"name": "Verify", "conclusion": "skipped"}])],
                                "Native", ("Verify",))

    def test_retired_historical_entry_points_do_not_exist(self):
        for name in ("TAG", "SOURCE", "WIDGET_RUN", "WIDGET_ARTIFACTS", "RELEASE_ASSETS",
                     "release_receipt", "widget_receipts", "plan"):
            self.assertFalse(hasattr(gate, name), name)


if __name__ == "__main__":
    unittest.main()
