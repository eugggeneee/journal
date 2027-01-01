"""Host/guest provisioning contracts, not claimed native AVD success."""
import os
from pathlib import Path
import subprocess
import tempfile
import sys
import unittest

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/acceptance'))
import android_ready as ready


class AndroidHostCapacityTest(unittest.TestCase):
    def test_explicit_capacity_before_both_native_probes(self):
        native=(ROOT/'.github/workflows/native-app.yml').read_text().split('\n  android:',1)[1]
        motion=(ROOT/'.github/workflows/motion-review.yml').read_text()
        for workflow in (native,motion):
            runner=workflow.index('uses: reactivecircus/android-emulator-runner@')
            prefix,action=workflow[:runner],workflow[runner:]
            with self.subTest(workflow=workflow[:100]):
                self.assertIn("JOURNAL_AVD_CORES: '3'",prefix)
                self.assertIn('cores: 3',action)
                self.assertIn('ram-size: 4096M',action)
                self.assertIn('android_host.sh',prefix)
                self.assertNotIn('continue-on-error',action)
        self.assertIn('bash scripts/acceptance/android_host.sh "${projects[@]}"',native)
        self.assertIn('baseline/android',native)
        self.assertIn('android_host.sh --no-gradle-build',motion)

    def test_stop_builds_without_premature_adb_and_fail_closed(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            bindir=root/'bin'
            bindir.mkdir()
            trace=root/'trace'
            for name, script in {
                'nproc':'echo "$CORES"',
                'grep':'printf "MemTotal: 16000000 kB\\nMemAvailable: 10000000 kB\\n"',
                'awk':'test "$LOW_RAM" != true',
                'adb':'printf "unexpected early adb %s\\n" "$*" >> "$TRACE"; exit 127',
                'cat':'echo "synthetic PSI for host script test"',
            }.items():
                command=bindir/name
                command.write_text('#!/bin/bash\n'+script+'\n')
                command.chmod(0o700)
            projects=[root/'candidate',root/'predecessor']
            for project in projects:
                project.mkdir()
                (project/'gradlew').write_text('''#!/bin/bash
echo "${PWD##*/} $*" >> "$TRACE"
test "$FAIL_GRADLE" != "${PWD##*/}"
''')
            def run(*args,**overrides):
                trace.write_text('')
                stale=root/'journal-adb-preboot-123-2-compare.ready'
                stale.write_text('stale')
                result=subprocess.run(['bash',str(ROOT/'scripts/acceptance/android_host.sh'),*(args or map(str,projects))],
                    env={**os.environ,'PATH':str(bindir)+os.pathsep+os.environ['PATH'],
                         'TRACE':str(trace),'CORES':'4','GITHUB_ACTIONS':'true','RUNNER_ENVIRONMENT':'github-hosted',
                         'GITHUB_RUN_ID':'123','GITHUB_RUN_ATTEMPT':'2','GITHUB_JOB':'compare','RUNNER_TEMP':str(root),
                         'FAIL_GRADLE':'none','LOW_RAM':'false',**overrides},capture_output=True,timeout=10)
                # The security guard must reject a non-CI invocation without
                # touching files; all authorized runs reset stale receipts
                # before resource/admission tests or Gradle work.
                self.assertEqual(stale.exists(),overrides.get('GITHUB_ACTIONS')=='false')
                return result.returncode,trace.read_text()
            expected='candidate --stop\npredecessor --stop\n'
            for env,order in [
                ({'GITHUB_ACTIONS':'false'},''),
                ({'CORES':'2'},''),
                ({'LOW_RAM':'true'},expected),
                ({'FAIL_GRADLE':'predecessor'},expected)]:
                with self.subTest(env=env):
                    code,log=run(**env)
                    self.assertNotEqual(code,0)
                    self.assertEqual(log,order)
            self.assertEqual(run(),(0,expected))
            self.assertEqual(run('--no-gradle-build'),(0,''))
            code,log=run('--no-gradle-build',str(projects[0]))
            self.assertNotEqual(code,0)
            self.assertEqual(log,'')
            code,log=run('--no-gradle-build',LOW_RAM='true')
            self.assertNotEqual(code,0)
            self.assertEqual(log,'')

    def test_live_capacity_and_clean_install_are_checked(self):
        self.assertTrue(hasattr(ready,'capacity'),'No actual guest capacity check')
        for online,mem,pkgs,ok in [
            ('0-2','MemTotal: 3898000 kB\n','',True),
            ('0-1','MemTotal: 3898000 kB\n','',False),
            ('0-2','MemTotal: 2461080 kB\n','',False),
            ('0-2','MemTotal: 3898000 kB\n','package:eugggeneee.journal\n',False),
            ('0-2','unavailable','',False),
            ('bad','MemTotal: 3898000 kB\n','',False)]:
            responses={('cat','/sys/devices/system/cpu/online'):online,
                       ('cat','/proc/meminfo'):mem,
                       ('pm','list','packages','eugggeneee.journal'):pkgs}
            read=lambda *args:responses[args]
            with self.subTest(online=online,mem=mem,packages=pkgs):
                if ok:
                    result=ready.capacity(read,3)
                    self.assertEqual(result,3898000)
                else:
                    with self.assertRaises(RuntimeError):
                        ready.capacity(read,3)
