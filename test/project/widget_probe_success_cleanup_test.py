"""Protect full Apple native proof from optional post-success simulator hangs."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
APPLE = (ROOT / ".github/workflows/widget-probes.yml").read_text().split(
    "\n  android:", 1
)[0]


def step(name):
    match = re.search(
        rf"(?m)^      - name: {re.escape(name)}\n(.*?)(?=^      - |^  \w|\Z)",
        APPLE,
        re.DOTALL,
    )
    if not match:
        raise AssertionError(f"Missing step: {name}")
    return match.group(1)


class AppleNativeSuccessCleanupTest(unittest.TestCase):
    def test_strict_render_and_required_artifact_are_never_best_effort(self):
        names = (
            "Compile signed production SwiftUI probe",
            "Independent reason, timeline and Russian grammar oracles",
            "Boot and install on one bounded simulator",
            "Render and verify seven real medium widgets first",
            "Render entire native family and state matrix",
            "Verify every planned image and record exact source",
            "Preserve full verified native matrix",
        )
        offsets = [APPLE.index(f"- name: {name}") for name in names]
        self.assertEqual(offsets, sorted(offsets))
        for name in names:
            body = step(name)
            with self.subTest(name=name):
                self.assertNotIn("continue-on-error:", body)
                self.assertNotIn("if:", body)
        artifact = step("Preserve full verified native matrix")
        self.assertIn("path: evidence/", artifact)
        self.assertIn("if-no-files-found: error", artifact)
        self.assertIn('python3 scripts/acceptance/verify.py "$DEVICE"',
                      step("Verify every planned image and record exact source"))

    def test_showcase_workflow_budget_covers_single_bounded_launch_and_watch(self):
        body = step("Render and verify seven real medium widgets first")
        minutes = int(re.search(r"timeout-minutes: (\d+)", body).group(1))
        self.assertEqual(minutes, 8)
        self.assertIn('bash scripts/acceptance/apple.sh showcase "$DEVICE"', body)
        script = (ROOT / "scripts/acceptance/apple.sh").read_text()
        container = int(re.search(r"limit (\d+) xcrun simctl get_app_container", script).group(1))
        launch = int(re.search(r"limit (\d+) xcrun simctl launch", script).group(1))
        watch = int(re.search(r'watch "\$container/Documents/showcase" "\$out" (\d+) \d+', script).group(1))
        self.assertEqual((container, launch, watch), (40, 210, 135))
        # Bounded container/launch may each take five extra termination seconds.
        # Leave time for the real PNG verifier even on a slow hosted runner.
        self.assertGreaterEqual(minutes * 60 - (container + launch + watch + 10), 60)

    def test_diagnostics_only_when_failure_or_cancelled_and_still_bounded(self):
        for name, timeout in (
            ("Read simulator state and stop disposable runner device", 3),
            ("Preserve diagnostics (and actual partial outputs on failure)", 4),
            ("Preserve incomplete native matrices for diagnosis", 4),
        ):
            body = step(name)
            with self.subTest(name=name):
                self.assertIn("if: failure() || cancelled()", body)
                self.assertIn(f"timeout-minutes: {timeout}", body)
        self.assertIn("path: diagnostics/",
                      step("Preserve diagnostics (and actual partial outputs on failure)"))
        partial = step("Preserve incomplete native matrices for diagnosis")
        self.assertIn("evidence/", partial)
        self.assertIn("quick/", partial)


if __name__ == "__main__":
    unittest.main()
