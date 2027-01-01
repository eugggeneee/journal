"""Replay the Pixel 6 boot failure without accepting any mocked run as a probe."""
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'scripts/acceptance'))
import android_ready as ready


class AndroidReadyTest(unittest.TestCase):
    def run_probe(self, focus, errors=lambda _: ''):
        elapsed = 0
        def sleep(seconds):
            nonlocal elapsed
            elapsed += seconds

        def read(*cmd):
            if cmd == ('getprop','sys.boot_completed'):
                return '1'
            if cmd == ('dumpsys','window','displays'):
                return 'mCurrentFocus=Window{u0 '+focus(elapsed)+'}'
            self.assertEqual(cmd, ('logcat','-b','events','-d','-s','am_anr'))
            return errors(elapsed)

        ready.wait(read, lambda:elapsed, sleep)
        return elapsed

    def test_late_boot_anr_stops_before_install(self):
        def anr(t):
            return '' if t < 12 else 'I am_anr  : [0,1064,com.android.systemui,550026765,executing service com.android.systemui/.keyguard.KeyguardService, waited 20026ms]'
        with self.assertRaisesRegex(RuntimeError,'ANR'):
            self.run_probe(lambda _:'com.google.android.apps.nexuslauncher/.Home',anr)
        with self.assertRaisesRegex(RuntimeError,'ANR'):
            self.run_probe(lambda _:'Application Not Responding: com.android.systemui')
        # The production native lifecycle gate must prove readiness before installing the app.
        source = (ROOT/'scripts/release/native_app.py').read_text()
        self.assertLess(source.index('scripts/acceptance/android_ready.py'), source.index("adb('install'"))

    def test_exact_system_startup_anrs_with_launcher_in_front_stop_gate(self):
        # Actual event rows from 53001234634, 53001234560.
        events=(
            '12-31 16:47:40.434   682  2216 I am_anr  : [0,1375,com.google.android.gms.persistent,-1597325755,Process ProcessRecord{5b77723 1375:com.google.android.gms.persistent/u0a146} failed to complete startup]',
            '12-31 16:47:28.143   677  2030 I am_anr  : [0,1423,com.google.android.gms.persistent,-1597325755,Process ProcessRecord{e8f61b 1423:com.google.android.gms.persistent/u0a146} failed to complete startup]',
            '12-31 19:48:25.369   695  2234 I am_anr  : [0,1269,com.android.phone,952647245,Broadcast of Intent { act=android.intent.action.SIM_STATE_CHANGED flg=0x15000010 xflg=0x4 cmp=com.android.phone/.vvm.VvmSimStateTracker (has extras) }]',
        )
        for event in events:
            with self.subTest(event=event),self.assertRaisesRegex(RuntimeError,'ANR'):
                self.run_probe(lambda _:'com.google.android.apps.nexuslauncher/.Home',
                               lambda t:'' if t<15 else event)

    def test_stable_launcher_required_and_bounded(self):
        for package in ('com.android.launcher3','com.google.android.apps.nexuslauncher'):
            start = self.run_probe(lambda t:'null' if t == 12 else package+'/.Home')
            self.assertGreaterEqual(start, 15+ready.STABLE_SECONDS)
        with self.assertRaises(TimeoutError):
            self.run_probe(lambda _:'null')
