"""ADB subprocess lifetime/readback contracts only; no simulated native pass."""
import os
from pathlib import Path
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/video'))
from android_anr import AnrWindow,evidence,FILES

ANR=b'12-31 04:30:14.133  684  2019 I am_anr  : [0,1064,com.android.systemui,550026765,executing service com.android.systemui/.keyguard.KeyguardService, waited 20026ms]\n'
HEADER=b'--------- beginning of events\n'


class AndroidMotionAnrTest(unittest.TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root=Path(temp.name)
        env=patch.dict(os.environ,PATH=str(self.root)+os.pathsep+os.environ['PATH'],FAKE=str(self.root))
        env.start()
        self.addCleanup(env.stop)
        adb=self.root/'adb'
        adb.write_text('''#!/bin/bash
set -eu
test "$1 $2 $3 $4 $5 $6 $7" = "-s emulator-5554 logcat -b events -v threadtime"
shift 7
if test "$1" = -d;then
  test "$2 $3" = "-s am_anr"
  cat "$FAKE/ring"
  exit
fi
test "$1 $2" = "-s am_anr"
cat "$FAKE/history"
touch "$FAKE/live"
exec sleep 30
''')
        adb.chmod(0o700)
        self.ring=self.root/'ring'
        self.ring.write_bytes(HEADER)
        (self.root/'history').write_bytes(HEADER)
        self.monitor=AnrWindow(self.root,'emulator-5554')
        self.addCleanup(self.monitor.stop)

    def start(self):
        self.monitor.start()
        end=time.monotonic()+3
        while not (self.root/'live').exists() and time.monotonic()<end:
            time.sleep(.005)
        self.assertTrue((self.root/'live').exists())

    def test_intermediate_anr_cannot_be_lost_by_rotated_events_buffer(self):
        (self.root/'history').write_bytes(HEADER+ANR)
        self.start()
        with self.assertRaisesRegex(ValueError,'com.android.systemui'):
            self.monitor.finish()
        self.assertEqual((self.root/FILES[1]).read_bytes(),HEADER+ANR)
        self.assertEqual((self.root/FILES[2]).read_bytes(),HEADER)

    def test_preexisting_event_stops_before_capture_and_is_preserved(self):
        self.ring.write_bytes(HEADER+ANR)
        with self.assertRaisesRegex(ValueError,'android-anr-before'):
            self.monitor.start()
        self.assertIsNone(self.monitor.proc)
        self.assertEqual((self.root/FILES[0]).read_bytes(),HEADER+ANR)

    def test_synchronous_tail_and_reader_health_are_both_required(self):
        self.start()
        self.ring.write_bytes(HEADER+ANR)
        with self.assertRaisesRegex(ValueError,'android-anr-after'):
            self.monitor.finish()

    def test_lost_reader_never_means_clean(self):
        self.start()
        self.monitor.proc.kill()
        self.monitor.proc.wait(timeout=2)
        with self.assertRaisesRegex(RuntimeError,'Lost'):
            self.monitor.finish()

    def test_raw_readback_is_bound_to_inputs(self):
        self.start()
        result=self.monitor.finish()
        self.assertEqual(result,evidence(self.root,'emulator-5554'))
        (self.root/FILES[1]).write_bytes(b'')
        self.assertNotEqual(result,evidence(self.root,'emulator-5554'))
        (self.root/FILES[1]).write_bytes(b'unexpected format\n')
        with self.assertRaises(ValueError):
            evidence(self.root,'emulator-5554')
        with self.assertRaises(ValueError):
            AnrWindow(self.root,'physical-device')
