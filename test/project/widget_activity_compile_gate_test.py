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
        self.assertIn("static func trackingWindow(_ projection: PublicProjection?", activity)
        self.assertIn("let verified = day.verifiedAtMs, isFresh(verified, now: now)", activity)
        self.assertIn("JournalWidgetBoundary.trackingWindow(projection,epoch:epoch,", activity)
        self.assertIn("state.endMs == window.nextBellMs", activity)
        self.assertIn('let segment = integer("segmentEndMs"), start < segment, segment <= end', activity)
        self.assertIn("window.accepts(start:request.startMs,end:request.endMs,segmentEnd:request.segmentEndMs)", activity)
        self.assertIn("guard command == token, let latest = eligible(request)", activity)
        self.assertIn("endMs:latest.nextBellMs,lesson:latest.number", activity)
        self.assertIn("staleDate:WidgetRefreshCore.date(latest.validThroughMs)", activity)
        self.assertIn("await activity.update(ActivityContent(state:activity.content.state,staleDate:deadline))", activity)
        self.assertIn("guard let stale = activity.content.staleDate, stale > Date()", activity)
        self.assertIn("return deadline <= WidgetRefreshCore.date(window.validThroughMs)", activity)
        view = (sources / "ios_v2/JournalActivityView.swift").read_text()
        self.assertIn("JournalWidgetBoundary.trackingInactiveTitle(nextBellMs:context.state.endMs", view)
        self.assertIn("await reconcileCurrent()", activity)
        self.assertIn("if let predecessor { await predecessor.value }", activity)
        self.assertIn("includeHome:false,includeConfig:false", activity)
        bridge = (sources / "Bridge.swift").read_text()
        self.assertNotIn("reconcile(epoch:", bridge)
        self.assertIn("guard foreground, #available(iOS 17.0, *)", bridge)
        self.assertIn("DispatchQueue.main.async { result(true) }\n                    reconcileTracking()", bridge)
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

    def test_native_release_truth_requires_the_same_activity_boundary_oracle(self):
        script = (ROOT / "scripts/acceptance/apple.sh").read_text()
        self.assertIn("test/project/widget_activity_freshness.swift", script)
        self.assertIn('"$tmp/activity-boundary" | tee "$diag/activity-boundary.txt"', script)
        self.assertIn('"$diag/activity-boundary.txt" "$out/"', script)


if __name__ == "__main__":
    unittest.main()
