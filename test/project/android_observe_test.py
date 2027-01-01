"""Regression cases for AVD capture infrastructure; not native render evidence."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
HELPERS = ROOT/'scripts/acceptance/android_observe.sh'
# Format and reason from real partial artifact 18303897909, run 52900510463.
SYSTEM_UI_ANR = '12-31 04:30:14.133   684  2019 I am_anr  : [0,1064,com.android.systemui,550026765,executing service com.android.systemui/.keyguard.KeyguardService, waited 20026ms]\n'


class AndroidObserverTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.local = self.root/'current.xml'
        self.remote = self.root/'remote'
        self.events = self.root/'events'
        self.events.write_text('--------- beginning of events\n')
        adb = self.root/'adb'
        adb.write_text('''#!/bin/bash
set -eu
case "$1 $2" in
  'shell rm') test "$MODE" != rm-fails && rm -f "$REMOTE";;
  'shell uiautomator') case "$MODE" in
      dump-fails) exit 1;; no-file) exit 0;; *) echo "<current/>" > "$REMOTE";; esac;;
  'exec-out cat') cat "$REMOTE"; test "$MODE" != cat-fails;;
  'logcat -b') test "$MODE" != disconnected && cat "$EVENTS";;
  *) exit 99;;
esac
''')
        adb.chmod(0o700)

    def invoke(self, name, mode='ok'):
        return subprocess.run(['bash','-euc','source "$1"; "$2" "$3"','probe',str(HELPERS),name,str(self.local)],
                env={**os.environ,'PATH':str(self.root)+os.pathsep+os.environ['PATH'],
                     'MODE':mode,'REMOTE':str(self.remote),'EVENTS':str(self.events)},
                capture_output=True,timeout=5)

    def test_failed_or_unwritten_repeated_dump_never_returns_prior_or_partial_xml(self):
        for mode in ('rm-fails','dump-fails','no-file','cat-fails'):
            with self.subTest(mode=mode):
                self.local.write_text('<old-local/>')
                self.remote.write_text('<old-remote/>')
                self.assertNotEqual(self.invoke('android_fresh_dump',mode).returncode,0)
                self.assertEqual(self.local.read_bytes(),b'')
        self.assertEqual(self.invoke('android_fresh_dump').returncode,0)
        self.assertEqual(self.local.read_text(),'<current/>\n')

    def test_infrastructure_and_app_anrs_remain_raw_and_block(self):
        self.assertEqual(self.invoke('android_no_anr').returncode,0)
        for package in ('com.android.systemui','com.google.android.apps.nexuslauncher','eugggeneee.journal'):
            with self.subTest(package=package):
                raw=SYSTEM_UI_ANR.replace('com.android.systemui',package)
                self.events.write_text(raw)
                result=self.invoke('android_no_anr')
                self.assertNotEqual(result.returncode,0)
                self.assertIn(package,result.stderr.decode())
                self.assertEqual(self.local.read_text(),raw)
        self.assertNotEqual(self.invoke('android_no_anr','disconnected').returncode,0)
