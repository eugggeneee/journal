"""Verify the cold-boot SDK hook without installing any SDK or launching any AVD."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[2]
HOOK=ROOT/'scripts/acceptance/android_adb.sh'


class AndroidAdbPrebootTest(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name)
        self.sdk=self.root/'SDK with space'
        self.adb=self.sdk/'platform-tools'/'adb'
        self.adb.parent.mkdir(parents=True)
        self.trace=self.root/'trace'
        self.trace.write_text('')
        self.adb.write_text('''#!/bin/bash
echo "$1" >> "$TRACE"
if [[ "$1" == version ]]; then
  echo 'Android Debug Bridge version 1.0.41'
elif [[ "$1" == start-server ]]; then
  test "$FAIL_ADB" != true
else
  exit 99
fi
''')
        self.adb.chmod(0o700)
        self.receipt=self.root/'journal-adb-preboot-123-2-compare.ready'
        self.env={**os.environ,'PATH':'/usr/bin:/bin','ANDROID_HOME':str(self.sdk),
                  'RUNNER_TEMP':str(self.root),'GITHUB_RUN_ID':'123','GITHUB_RUN_ATTEMPT':'2',
                  'GITHUB_JOB':'compare','GITHUB_ACTIONS':'true','RUNNER_ENVIRONMENT':'github-hosted',
                  'TRACE':str(self.trace),'FAIL_ADB':'false'}

    def invoke(self,*args,**env):
        return subprocess.run(['bash',str(HOOK),*args],capture_output=True,timeout=10,
                              env={**self.env,**env})

    def test_both_pinned_action_jobs_use_sdk_hook_and_guarded_entrypoint(self):
        for workflow in ('widget-probes.yml','motion-review.yml'):
            value=(ROOT/'.github/workflows'/workflow).read_text()
            with self.subTest(workflow=workflow):
                action=value.index('uses: reactivecircus/android-emulator-runner@a421e43855164a8197daf9d8d40fe71c6996bb0d')
                self.assertIn('pre-emulator-launch-script: bash scripts/acceptance/android_adb.sh start',value[action:])
                self.assertIn('script: bash scripts/acceptance/android_adb.sh probe ',value[action:])
                self.assertNotIn('adb start-server',(ROOT/'scripts/acceptance/android_host.sh').read_text())

    def test_valid_sdk_path_not_on_path_runs_adb_and_one_protected_probe(self):
        self.assertEqual(self.invoke('reset').returncode,0)
        self.assertEqual(self.invoke('start').returncode,0)
        trace=self.trace.read_text()
        self.assertEqual(trace,'version\nstart-server\n')
        self.assertTrue(self.receipt.is_file())
        result=self.invoke('probe','bash','-c','command -v adb')
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual(result.stdout.strip().decode(),str(self.adb))
        self.assertFalse(self.receipt.exists())
        self.assertNotEqual(self.invoke('probe','true').returncode,0)

    def test_diagnostic_hook_failure_cannot_admit_native_motion(self):
        bindir=self.root/'bin'; bindir.mkdir()
        python=bindir/'python3'
        python.write_text('#!/bin/bash\n[[ "$1" == */android_preboot_host.py ]] || exit 99\n'
                          'echo host-diagnostic >> "$TRACE"\n'
                          'test "$FAIL_HOST" != true\n')
        python.chmod(0o700)
        env={'PATH':str(bindir)+':/usr/bin:/bin'}
        self.assertEqual(self.invoke('reset').returncode,0)
        result=self.invoke('start','--host-diagnostics',FAIL_HOST='true',**env)
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(self.trace.read_text(),'version\nstart-server\nhost-diagnostic\n')
        self.assertFalse(self.receipt.exists())
        self.assertNotEqual(self.invoke('probe','true').returncode,0)
        self.assertEqual(self.invoke('start','--host-diagnostics',FAIL_HOST='false',**env).returncode,0)
        self.assertTrue(self.receipt.exists())
        self.assertEqual(self.invoke('probe','true').returncode,0)

    def test_missing_sdk_or_unusable_adb_or_start_failure_is_terminal(self):
        self.assertEqual(self.invoke('reset').returncode,0)
        self.adb.chmod(0o600)
        noexec=self.invoke('start')
        self.assertNotEqual(noexec.returncode,0)
        self.assertIn(b'ADB executable missing',noexec.stderr)
        self.adb.chmod(0o700)
        fail=self.invoke('start',FAIL_ADB='true')
        self.assertNotEqual(fail.returncode,0)
        self.assertIn(b'ADB start-server failed',fail.stderr)
        self.assertFalse(self.receipt.exists())
        self.adb.unlink()
        missing=self.invoke('start')
        self.assertNotEqual(missing.returncode,0)
        self.assertIn(b'ADB executable missing',missing.stderr)
        self.assertFalse(self.receipt.exists())

    def test_absent_hook_stale_receipt_wrong_attempt_or_changed_binary_blocks_probe(self):
        self.receipt.write_text('stale')
        self.assertEqual(self.invoke('reset').returncode,0)
        self.assertFalse(self.receipt.exists())
        with self.subTest('missing hook'):
            fail=self.invoke('probe','bash','-c','echo UNSAFE')
            self.assertNotEqual(fail.returncode,0)
            self.assertNotIn(b'UNSAFE',fail.stdout)
        self.assertEqual(self.invoke('start').returncode,0)
        with self.subTest('different attempt'):
            self.assertNotEqual(self.invoke('probe','true',GITHUB_RUN_ATTEMPT='3').returncode,0)
        with self.subTest('duplicate hook'):
            self.assertNotEqual(self.invoke('start').returncode,0)
        with self.subTest('updated binary'):
            with self.adb.open('a') as f:f.write('# changed\n')
            fail=self.invoke('probe','bash','-c','echo UNSAFE')
            self.assertNotEqual(fail.returncode,0)
            self.assertNotIn(b'UNSAFE',fail.stdout)
