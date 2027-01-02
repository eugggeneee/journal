"""Android production wiring for the JVM ordering predicate and one native queue."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


class TrackingOrderTests(unittest.TestCase):
    def test_foreground_rejects_an_older_same_live_confirmation_before_mutating(self):
        tracking = (ROOT / 'scripts/tracking/android/LessonTracking.java').read_text()
        sync = tracking.split('static boolean sync(', 1)[1].split('static boolean supported()', 1)[0]
        guard = sync.split('latest = fresh;', 1)[0]
        self.assertIn('LessonWindow confirmed = current(c, now);', guard)
        self.assertIn('fresh != null && fresh.olderThanLive(confirmed, now)', guard)
        self.assertIn('received || activeToken(c,', guard)
        self.assertIn('state.getString(TOKEN, null)', guard)
        self.assertIn('state.getLong(DEADLINE, -1)', guard)
        self.assertIn('return false;', guard)
        self.assertIn('reconcile(c);', sync.split('latest = fresh;', 1)[1])

    def test_tracking_commands_and_headless_refresh_share_one_serial_queue(self):
        base = ROOT / 'scripts/tracking/android'
        self.assertIn('Executors.newSingleThreadExecutor()', (base / 'LessonTracking.java').read_text())
        self.assertIn('LessonTracking.QUEUE.execute(', (base / 'LessonTrackingEvents.java').read_text())
        app = (base / 'LessonTrackingApplication.java').read_text()
        self.assertIn('LessonTracking.QUEUE.execute(', app.split('public void refreshActiveLesson', 1)[1])
        self.assertIn('LessonTracking.refreshActive(this, observation)', app)
        activity = (ROOT / 'scripts/icons/setup_android.py').read_text()
        self.assertIn('LessonTracking.QUEUE.execute {', activity)
        for command in ('syncTracking', 'refreshActiveTracking', 'trackNow', 'stopTracking'):
            self.assertIn(f'"{command}" -> trackOperation(result)', activity)


if __name__ == '__main__':
    unittest.main()
