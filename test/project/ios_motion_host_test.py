"""Portable host-registry regressions, never a substitute native recording."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import Mock,patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/video'))
import motion_review as motion
import ios_motion_host as host
import ios_capture_supervisor as supervisor
import record

UDID='A28350C0-960E-46DD-934E-3E92B7B6C8C1'
SYSTEM=b'{"com.apple.Preferences" = { CFBundleIdentifier = "com.apple.Preferences"; };}'


class HostReadiness(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name)
        self.out=self.root/'out'
        self.out.mkdir()

    def registry(self, data=SYSTEM):
        calls=[]
        def run(command,timeout):
            calls.append((command,timeout))
            if command==['xcrun','simctl','help','listapps']:
                return subprocess.CompletedProcess(command,0,b'listapps <device>',b'')
            if command==['xcrun','simctl','listapps',UDID]:
                return subprocess.CompletedProcess(command,0,data,b'')
            self.fail(repr(command))
        return run,calls

    def test_real_public_registry_probe_requires_settings_and_no_prior_journal(self):
        run,calls=self.registry()
        with patch.object(host,'run_command',side_effect=run), \
                patch.object(host,'host_resources',return_value={'scope':'host-read-only'}):
            result=host.preflight(self.out,UDID)
        self.assertTrue(result['readiness'])
        self.assertEqual(result['device'],UDID)
        self.assertEqual([x[0] for x in calls],[['xcrun','simctl','help','listapps'],
                         ['xcrun','simctl','listapps',UDID]])
        self.assertTrue(all(0<x[1]<=30 for x in calls))
        self.assertEqual(json.loads((self.out/'ios-readiness.json').read_text()),result)
        self.assertFalse((self.out/'installed.json').exists())
        self.assertNotIn(SYSTEM.decode(),(self.out/'ios-readiness.json').read_text())

    def test_supported_help_may_be_printed_on_stderr_but_registry_must_be_stdout(self):
        run,_=self.registry()
        def native(command,timeout):
            if command[2]=='help':
                return subprocess.CompletedProcess(command,0,b'',b'Usage: listapps <device>')
            return run(command,timeout)
        with patch.object(host,'run_command',side_effect=native), \
                patch.object(host,'host_resources',return_value={}):
            self.assertTrue(host.preflight(self.out,UDID)['readiness'])
        (self.out/'ios-readiness.json').unlink()
        def stderr_only(command,timeout):
            if command[2]=='help':
                return native(command,timeout)
            return subprocess.CompletedProcess(command,0,b'',SYSTEM)
        with patch.object(host,'run_command',side_effect=stderr_only), \
                patch.object(host,'host_resources',return_value={}),self.assertRaisesRegex(RuntimeError,'registry'):
            host.preflight(self.out,UDID)
        self.assertFalse(json.loads((self.out/'ios-readiness.json').read_text())['readiness'])

    def test_expired_readiness_response_never_enters_install(self):
        with patch.object(host.time,'monotonic',side_effect=[0,1,31]), \
                patch.object(host,'probe',return_value=({'returncode':0},b'listapps usage')), \
                patch.object(host,'registry',return_value={'returncode':0,'settingsToken':True,'journalToken':False}), \
                patch.object(host,'host_resources',return_value={}),self.assertRaisesRegex(RuntimeError,'registry'):
            host.preflight(self.out,UDID)
        self.assertFalse(json.loads((self.out/'ios-readiness.json').read_text())['readiness'])

    def test_missing_system_bundle_or_prior_journal_is_not_readiness(self):
        for data in (b'',b'com.apple.PreferencesFake',SYSTEM+b' "eugggeneee.journal"'):
            run,_=self.registry(data)
            with self.subTest(data=data),patch.object(host,'run_command',side_effect=run), \
                    patch.object(host,'host_resources',return_value={}),self.assertRaisesRegex(RuntimeError,'registry'):
                host.preflight(self.out,UDID)
            self.assertFalse(json.loads((self.out/'ios-readiness.json').read_text())['readiness'])
            (self.out/'ios-readiness.json').unlink()

    def test_tour_registry_allows_intentionally_installed_predecessor_without_sealing(self):
        for data in (SYSTEM,SYSTEM+b' "eugggeneee.journal"'):
            run,_=self.registry(data)
            with self.subTest(data=data),patch.object(host,'run_command',side_effect=run), \
                    patch.object(host,'host_resources',return_value={}):
                result=host.preflight(self.out,UDID,stage='tour')
            self.assertTrue(result['readiness'])
            self.assertEqual(result['stage'],'tour')
            self.assertEqual(result['registry']['journalToken'],b'eugggeneee.journal' in data)
            self.assertFalse((self.out/'installed.json').exists())
            (self.out/'ios-tour-readiness.json').unlink()

    def test_timed_out_or_unsupported_registry_cannot_continue(self):
        for code in ('timeout','not-supported'):
            run,calls=self.registry()
            def native(command,timeout):
                if command[2]=='help' and code=='not-supported':
                    return subprocess.CompletedProcess(command,1,b'',b'unsupported')
                if command[2]=='listapps':
                    calls.append((command,timeout))
                    raise subprocess.TimeoutExpired(command,timeout)
                return run(command,timeout)
            with self.subTest(code=code),patch.object(host,'run_command',side_effect=native), \
                    patch.object(host,'host_resources',return_value={}),self.assertRaisesRegex(RuntimeError,'registry'):
                host.preflight(self.out,UDID)
            proof=json.loads((self.out/'ios-readiness.json').read_text())
            self.assertFalse(proof['readiness'])
            self.assertFalse((self.out/'installed.json').exists())
            if code=='not-supported':
                self.assertFalse(calls)
            else:
                self.assertEqual(proof['registry']['error'],'TimeoutExpired')
            (self.out/'ios-readiness.json').unlink()

    def test_actual_registry_timeout_process_reaped_no_other_session_touched(self):
        before=time.monotonic()
        with subprocess.Popen([sys.executable,'-c','import sys;sys.stdin.read()'],
                              stdin=subprocess.PIPE,start_new_session=True) as other:
            try:
                with self.assertRaises(subprocess.TimeoutExpired):
                    host.run_command([sys.executable,'-c','import time;time.sleep(30)'],.1)
                self.assertLess(time.monotonic()-before,5)
                self.assertIsNone(other.poll())
            finally:
                other.communicate(b'',timeout=3)

    def test_failed_authority_diagnostic_exact_command_only_never_replaces_receipt(self):
        run,calls=self.registry(SYSTEM+b' "eugggeneee.journal"')
        error=subprocess.TimeoutExpired(['xcrun','simctl','get_app_container',UDID,
                                         'eugggeneee.journal','app'],35)
        with patch.object(host,'run_command',side_effect=run), \
                patch.object(host,'host_resources',return_value={'load':'observed'}):
            host.capture_timeout(self.out,UDID,'tour',error)
        receipt=json.loads((self.out/'ios-tour-authority-timeout.json').read_text())
        self.assertTrue(receipt['diagnosticOnly'])
        self.assertTrue(receipt['registry']['journalToken'])
        self.assertEqual(receipt['authorityTimeoutSeconds'],35)
        self.assertEqual([x[0] for x in calls],[['xcrun','simctl','listapps',UDID]])
        self.assertFalse((self.out/'installed.json').exists())
        self.assertFalse(host.authority_timeout(subprocess.TimeoutExpired(
            ['xcrun','simctl','get_app_container','foreign','eugggeneee.journal','app'],35),UDID))

    def test_cumulative_observation_failure_keeps_timing_before_optional_aggregate_host(self):
        report=dict(deadlineSeconds=35,elapsedSeconds=41,livePID=44,error='TimeoutError',stages=[])
        path=self.out/'ios-tour-install-observation.json'
        def resources():
            self.assertTrue(path.is_file())
            self.assertEqual(json.loads(path.read_text()),dict(report,diagnosticOnly=True,device=UDID))
            return {'scope':'host-read-only'}
        with patch.object(host,'host_resources',side_effect=resources) as aggregate, \
                patch.object(host,'registry') as registry:
            host.capture_install_observation(self.out,UDID,report,include_host=True)
        aggregate.assert_called_once_with()
        registry.assert_not_called()
        proof=json.loads((self.out/'ios-tour-install-observation-host.json').read_text())
        self.assertEqual(proof,dict(diagnosticOnly=True,device=UDID,host={'scope':'host-read-only'}))
        self.assertFalse((self.out/'installed.json').exists())
        # A duplicate failure cannot overwrite the first original report.
        with patch.object(host,'host_resources') as aggregate:
            host.capture_install_observation(self.out,UDID,dict(report,elapsedSeconds=99),include_host=True)
        aggregate.assert_not_called()
        self.assertEqual(json.loads(path.read_text())['elapsedSeconds'],41)
        path.unlink()
        with patch.object(host,'host_resources') as aggregate:
            host.capture_install_observation(self.out,UDID,report,include_host=False)
        aggregate.assert_not_called()
        self.assertEqual(json.loads(path.read_text())['error'],'TimeoutError')

    def test_tour_registry_failure_preserves_primary_launch_failure(self):
        launch_error=ValueError('original native encoder rejection')
        readiness=RuntimeError('Native simulator app registry not ready')
        with patch.dict(motion.os.environ,dict(GITHUB_ACTIONS='true',RUNNER_ENVIRONMENT='github-hosted',
                       SOURCE_SHA='x',RECIPE_SHA='x')), \
                patch.object(motion,'read',side_effect=lambda *a,**k:'' if 'diff' in a else 'x'), \
                patch.object(motion,'ios_launch_admission',return_value=(self.root/'Runner.app','f'*64,'a'*64)),patch.object(record,'create_device',return_value=(UDID,{})), \
                patch.object(motion,'AppleReview',return_value=Mock(failure=None)), \
                patch.object(motion,'HTTPServer'),patch.object(motion.threading,'Thread'), \
                patch.object(motion,'dispose_ios_capture'), \
                patch.object(host,'preflight',side_effect=[None,readiness]) as preflight, \
                patch.object(motion,'startup',side_effect=launch_error) as launch, \
                patch.object(supervisor,'guarded_capture') as tour, self.assertRaises(ValueError) as got:
            motion.capture(self.root,self.root/'capture','ios',True)
        self.assertIs(got.exception,launch_error)
        self.assertEqual(preflight.call_count,2)
        self.assertEqual(preflight.call_args.kwargs,{'stage':'tour'})
        launch.assert_called_once()
        tour.assert_not_called()
        self.assertIn('original native encoder rejection',(self.root/'capture'/'launch-error.txt').read_text())

    def test_capture_aborts_before_install_when_registry_unready(self):
        error=RuntimeError('Native simulator app registry not ready')
        with patch.dict(motion.os.environ,dict(GITHUB_ACTIONS='true',RUNNER_ENVIRONMENT='github-hosted',
                       SOURCE_SHA='x',RECIPE_SHA='x')), \
                patch.object(motion,'read',side_effect=lambda *a,**k:'' if 'diff' in a else 'x'), \
                patch.object(motion,'ios_launch_admission',return_value=(self.root/'Runner.app','f'*64,'a'*64)),patch.object(record,'create_device',return_value=(UDID,{})), \
                patch.object(motion,'AppleReview',return_value=Mock(failure=None)), \
                patch.object(motion,'HTTPServer'),patch.object(motion.threading,'Thread'), \
                patch.object(motion,'dispose_ios_capture') as dispose, \
                patch.object(host,'preflight',side_effect=error) as preflight, \
                patch.object(motion,'startup') as launch, \
                patch.object(supervisor,'guarded_capture') as tour, self.assertRaises(RuntimeError) as got:
            motion.capture(self.root,self.root/'capture','ios',True)
        self.assertIs(got.exception,error)
        preflight.assert_called_once_with(self.root/'capture',UDID)
        launch.assert_not_called()
        tour.assert_not_called()
        dispose.assert_called_once()


if __name__=='__main__':unittest.main()
