"""Protect the actual Runner ActivityKit compile path found by release #100."""
from pathlib import Path
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]


class ActivityKitCompileGateTest(unittest.TestCase):
    def test_activity_cli_emits_the_same_app_only_source_closure(self):
        install = ROOT / "scripts/widgets/install.py"
        activity = subprocess.check_output(
            [sys.executable, str(install), "activity"], text=True
        )
        sources = ROOT / "scripts/widgets"
        shared = "\n".join(
            (sources / name).read_text()
            for name in (
                "WidgetStore.swift", "WidgetProjection.swift",
                "WidgetRefreshCore.swift", "WidgetRefreshStore.swift",
            )
        ) + "\n"
        expected = (
            shared
            + (sources / "ios_v2/JournalActivityModel.swift").read_text() + "\n"
            + (sources / "ios_v2/JournalActivityController.swift").read_text() + "\n\n"
        )
        self.assertEqual(activity, expected)
        self.assertIn("activity_source(shared)+(HERE/'Bridge.swift').read_text()", install.read_text())
        self.assertIn("static func isFresh(_ stamp: Int64?, now: Int64) -> Bool", activity)
        self.assertIn("JournalWidgetBoundary.isFresh(day.verifiedAtMs,now:n)", activity)
        self.assertIn("JournalWidgetBoundary.isFresh(day?.verifiedAtMs,now:n)", activity)
        self.assertNotIn("day?.verifiedAtMs.map", activity)
        widget = subprocess.check_output(
            [sys.executable, str(install), "swift"], text=True
        )
        self.assertNotIn("enum JournalActivityController", widget)

    def test_workflow_typechecks_app_only_activity_and_runs_native_freshness_oracle(self):
        workflow = (ROOT / ".github/workflows/widgetkit.yml").read_text()
        gate = workflow.split("Проверить настоящую реализацию ActivityKit для Runner", 1)[1]
        self.assertIn("install.py activity", gate)
        self.assertIn("swiftc -typecheck -parse-as-library -swift-version 5", gate)
        self.assertIn("-target arm64-apple-ios15.0-simulator", gate)
        self.assertNotIn("-application-extension", gate)
        self.assertIn("test/project/widget_activity_freshness.swift", gate)
        self.assertIn('"$RUNNER_TEMP/activity-freshness"', gate)


if __name__ == "__main__":
    unittest.main()
