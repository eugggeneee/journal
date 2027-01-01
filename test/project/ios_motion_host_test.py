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
        self.developer=self.root/'Xcode'/'Contents'/'Developer';self.developer.mkdir(parents=True)
        self.simctl=self.developer/'usr'/'bin'/'simctl';self.simctl.parent.mkdir(parents=True)
        self.simctl.write_text('unit mock simctl identity');self.simctl.chmod(0o755)
        self.xcrun=self.root/'bin'/'xcrun';self.xcrun.parent.mkdir();self.xcrun.write_text('unit mock xcrun identity');self.xcrun.chmod(0o755)
        self.env=patch.dict(os.environ,PATH=str(self.xcrun.parent)+os.pathsep+os.environ.get('PATH',''))
        self.env.start();self.addCleanup(self.env.stop)
        os.environ.pop('DEVELOPER_DIR',None)

    def registry(self, data=SYSTEM):
        calls=[]
        def run(command,timeout):
            calls.append((command,timeout))
            if command==['xcode-select','-p']:
                return subprocess.CompletedProcess(command,0,(str(self.developer)+'\n').encode(),b'')
            if command==['xcrun','--find','simctl']:
                return subprocess.CompletedProcess(command,0,(str(self.simctl)+'\n').encode(),b'')
            if command==['xcrun','simctl','listapps',UDID]:
                return subprocess.CompletedProcess(command,0,data,b'')
            self.fail(repr(command))
        return run,calls

    def test_static_help_timeout_is_not_a_live_registry_failure(self):
        # Reproduce both exact H7 originals: selected/lookup succeed, only
        # the static help command times out. The actual command is stronger.
        run,calls=self.registry()
        def native(command,timeout):
            if command==['xcrun','simctl','help','listapps']:
                raise subprocess.TimeoutExpired(command,timeout)
            return run(command,timeout)
        with patch.object(host,'run_command',side_effect=native),patch.object(host,'host_resources',return_value={}):
            support=host.bind_listapps_toolchain(self.out)
            self.assertTrue(host.preflight(self.out,UDID,support)['readiness'])
        self.assertEqual([x[0] for x in calls],[['xcode-select','-p'],['xcrun','--find','simctl'],
                         ['xcrun','simctl','listapps',UDID]])

    def test_preboot_tool_identity_and_fresh_reserved_budget_both_stages(self):
        run,calls=self.registry()
        clock=[100.0];booted=[False];registrations=[]
        def native(command,timeout):
            if command==['xcrun','simctl','help','listapps']:
                self.fail('Static help rerun despite actual H7 failures')
            if command==['xcrun','simctl','listapps',UDID]:
                self.assertTrue(booted[0])
                registrations.append(timeout);clock[0]+=0.7
                data=SYSTEM if len(registrations)==1 else SYSTEM+b' "eugggeneee.journal"'
                return subprocess.CompletedProcess(command,0,data,b'')
            self.assertFalse(booted[0]);return run(command,timeout)
        with patch.object(host.time,'monotonic',side_effect=lambda:clock[0]), \
                patch.object(host,'run_command',side_effect=native),patch.object(host,'host_resources',return_value={}):
            support=host.bind_listapps_toolchain(self.out)
            self.assertEqual(os.environ['DEVELOPER_DIR'],str(self.developer))
            proof=json.loads((self.out/'ios-listapps-toolchain.json').read_text())
            self.assertTrue(proof['toolchainVerified']);self.assertFalse(proof['capabilityProvenByFreshRegistry'])
            self.assertEqual(proof['stage'],'before-simulator-boot');self.assertEqual(proof['schema'],2)
            booted[0]=True;clock[0]+=600
            launch=host.preflight(self.out,UDID,support)
            clock[0]+=1200
            tour=host.preflight(self.out,UDID,support,stage='tour')
        self.assertEqual(len(registrations),2)
        self.assertTrue(all(0<x<=25 for x in registrations))
        for result in (launch,tour):
            self.assertEqual(result['schema'],2);self.assertEqual(result['staticHelpReservationSeconds'],5)
            self.assertEqual(result['registryBudgetSeconds'],25)
            self.assertTrue(result['toolchainIdentityVerified']);self.assertTrue(result['toolchainIdentityAfterRegistryVerified'])
            self.assertTrue(result['readiness']);self.assertTrue(result['capabilityProvenByFreshRegistry'])
            self.assertNotIn('help',result)
        self.assertEqual(launch['toolchainReceiptSHA256'],tour['toolchainReceiptSHA256'])
        self.assertFalse(launch['registry']['journalToken']);self.assertTrue(tour['registry']['journalToken'])
        self.assertNotEqual(launch['registry']['stdoutSHA256'],tour['registry']['stdoutSHA256'])
        self.assertFalse((self.out/'installed.json').exists())

    def test_toolchain_lookup_timeout_retains_preboot_receipt_without_live_query(self):
        run,calls=self.registry()
        def native(command,timeout):
            if command==['xcrun','--find','simctl']:
                self.assertEqual(timeout,5);raise subprocess.TimeoutExpired(command,timeout)
            return run(command,timeout)
        def observe_resources():
            self.assertTrue((self.out/'ios-listapps-toolchain.json').is_file())
            raise ValueError('Optional host counter failure')
        with patch.object(host,'run_command',side_effect=native), \
                patch.object(host,'host_resources',side_effect=observe_resources) as resources, \
                self.assertRaisesRegex(RuntimeError,'toolchain') as got:
            host.bind_listapps_toolchain(self.out)
        resources.assert_called_once()
        report=json.loads((self.out/'ios-listapps-toolchain.json').read_text())
        self.assertFalse(report['toolchainVerified']);self.assertFalse(report['capabilityProvenByFreshRegistry'])
        self.assertEqual(report['simctlLookup']['error'],'TimeoutExpired')
        self.assertTrue(any('Optional host counter failure' in n for n in got.exception.__notes__))
        self.assertFalse(any(x[0]==['xcrun','simctl','listapps',UDID] for x in calls))
        self.assertFalse((self.out/'ios-readiness.json').exists())

    def test_changed_pinned_developer_or_simctl_identity_never_queries_registry(self):
        run,calls=self.registry()
        with patch.object(host,'run_command',side_effect=run),patch.object(host,'host_resources',return_value={}):
            support=host.bind_listapps_toolchain(self.out)
            os.environ['DEVELOPER_DIR']=str(self.root/'foreign')
            with self.assertRaisesRegex(RuntimeError,'registry'):
                host.preflight(self.out,UDID,support)
            self.assertFalse(json.loads((self.out/'ios-readiness.json').read_text())['readiness'])
            (self.out/'ios-readiness.json').unlink();os.environ['DEVELOPER_DIR']=str(self.developer)
            self.simctl.write_text('changed identity')
            with self.assertRaisesRegex(RuntimeError,'registry'):
                host.preflight(self.out,UDID,support)
            self.assertFalse(json.loads((self.out/'ios-readiness.json').read_text())['readiness'])
        self.assertFalse(any(x[0]==['xcrun','simctl','listapps',UDID] for x in calls))

    def test_real_public_registry_probe_requires_settings_and_no_prior_journal(self):
        run,calls=self.registry()
        with patch.object(host,'run_command',side_effect=run), \
                patch.object(host,'host_resources',return_value={'scope':'host-read-only'}):
            support=host.bind_listapps_toolchain(self.out)
            result=host.preflight(self.out,UDID,support)
        self.assertTrue(result['readiness'])
        self.assertEqual(result['device'],UDID)
        self.assertEqual([x[0] for x in calls],[['xcode-select','-p'],['xcrun','--find','simctl'],
                         ['xcrun','simctl','listapps',UDID]])
        self.assertTrue(all(0<x[1]<=25 for x in calls))
        self.assertEqual(json.loads((self.out/'ios-readiness.json').read_text()),result)
        self.assertFalse((self.out/'installed.json').exists())
        self.assertNotIn(SYSTEM.decode(),(self.out/'ios-readiness.json').read_text())

    def test_live_registry_capability_requires_successful_stdout(self):
        support=self.prepare()
        for stdout,stderr,code in ((b'',SYSTEM,0),(SYSTEM,b'unsupported',1)):
            def native(command,timeout):
                self.assertEqual(command,['xcrun','simctl','listapps',UDID])
                return subprocess.CompletedProcess(command,code,stdout,stderr)
            with self.subTest(stdout=stdout,code=code),patch.object(host,'run_command',side_effect=native), \
                    patch.object(host,'host_resources',return_value={}),self.assertRaisesRegex(RuntimeError,'registry'):
                host.preflight(self.out,UDID,support)
            receipt=json.loads((self.out/'ios-readiness.json').read_text())
            self.assertFalse(receipt['readiness']);self.assertFalse(receipt['capabilityProvenByFreshRegistry'])
            (self.out/'ios-readiness.json').unlink()

    def prepare(self):
        run,_=self.registry()
        with patch.object(host,'run_command',side_effect=run),patch.object(host,'host_resources',return_value={}):
            return host.bind_listapps_toolchain(self.out)

    def test_expired_readiness_response_never_enters_install(self):
        support=self.prepare()
        with patch.object(host.time,'monotonic',side_effect=[0,1,25.00001]), \
                patch.object(host,'registry',return_value={'command':['xcrun','simctl','listapps',UDID],'returncode':0,'settingsToken':True,'journalToken':False}) as registry, \
                patch.object(host,'host_resources',return_value={}),self.assertRaisesRegex(RuntimeError,'registry'):
            host.preflight(self.out,UDID,support)
        registry.assert_called_once()
        self.assertEqual(registry.call_args.args[1],24)
        self.assertFalse(json.loads((self.out/'ios-readiness.json').read_text())['readiness'])

    def test_missing_system_bundle_or_prior_journal_is_not_readiness(self):
        support=self.prepare()
        for data in (b'',b'com.apple.PreferencesFake',SYSTEM+b' "eugggeneee.journal"'):
            run,calls=self.registry(data)
            with self.subTest(data=data),patch.object(host,'run_command',side_effect=run), \
                    patch.object(host,'host_resources',return_value={}),self.assertRaisesRegex(RuntimeError,'registry'):
                host.preflight(self.out,UDID,support)
            self.assertEqual([x[0] for x in calls],[['xcrun','simctl','listapps',UDID]])
            self.assertFalse(json.loads((self.out/'ios-readiness.json').read_text())['readiness'])
            (self.out/'ios-readiness.json').unlink()

    def test_tour_registry_allows_intentionally_installed_predecessor_without_sealing(self):
        support=self.prepare()
        for data in (SYSTEM,SYSTEM+b' "eugggeneee.journal"'):
            run,calls=self.registry(data)
            with self.subTest(data=data),patch.object(host,'run_command',side_effect=run), \
                    patch.object(host,'host_resources',return_value={}):
                result=host.preflight(self.out,UDID,support,stage='tour')
            self.assertEqual([x[0] for x in calls],[['xcrun','simctl','listapps',UDID]])
            self.assertTrue(result['readiness'])
            self.assertEqual(result['stage'],'tour')
            self.assertEqual(result['registry']['journalToken'],b'eugggeneee.journal' in data)
            self.assertFalse((self.out/'installed.json').exists())
            (self.out/'ios-tour-readiness.json').unlink()

    def test_timed_out_registry_and_stale_positive_launch_cannot_continue(self):
        support=self.prepare();run,calls=self.registry()
        with patch.object(host,'run_command',side_effect=run),patch.object(host,'host_resources',return_value={}):
            self.assertTrue(host.preflight(self.out,UDID,support)['capabilityProvenByFreshRegistry'])
        def timeout(command,budget):
            self.assertEqual(command,['xcrun','simctl','listapps',UDID]);self.assertLessEqual(budget,25)
            raise subprocess.TimeoutExpired(command,budget)
        with patch.object(host,'run_command',side_effect=timeout) as live,patch.object(host,'host_resources',return_value={}), \
                self.assertRaisesRegex(RuntimeError,'registry'):
            host.preflight(self.out,UDID,support,stage='tour')
        live.assert_called_once()
        proof=json.loads((self.out/'ios-tour-readiness.json').read_text())
        self.assertFalse(proof['readiness']);self.assertFalse(proof['capabilityProvenByFreshRegistry'])
        self.assertEqual(proof['registry']['error'],'TimeoutExpired')
        self.assertFalse((self.out/'installed.json').exists())

    def test_toolchain_identity_changed_during_live_registry_is_rejected(self):
        support=self.prepare();run,_=self.registry()
        def native(command,timeout):
            result=run(command,timeout);self.xcrun.write_text('changed while query in flight');return result
        with patch.object(host,'run_command',side_effect=native),patch.object(host,'host_resources',return_value={}), \
                self.assertRaisesRegex(RuntimeError,'registry'):
            host.preflight(self.out,UDID,support)
        proof=json.loads((self.out/'ios-readiness.json').read_text())
        self.assertTrue(proof['toolchainIdentityVerified']);self.assertFalse(proof['toolchainIdentityAfterRegistryVerified'])
        self.assertFalse(proof['capabilityProvenByFreshRegistry'])

    def test_invalid_device_wrong_command_or_malformed_tokens_never_prove_capability(self):
        support=self.prepare()
        with patch.object(host,'registry') as live,self.assertRaisesRegex(ValueError,'UDID'):
            host.preflight(self.out,'booted',support)
        live.assert_not_called()
        valid={'command':['xcrun','simctl','listapps',UDID],'returncode':0,'settingsToken':True,'journalToken':False}
        for query in (dict(valid,command=['xcrun','simctl','listapps','booted']),dict(valid,settingsToken='true'),
                      {k:v for k,v in valid.items() if k!='journalToken'}):
            with self.subTest(query=query),patch.object(host,'registry',return_value=query), \
                    patch.object(host,'host_resources',return_value={}),self.assertRaisesRegex(RuntimeError,'registry'):
                host.preflight(self.out,UDID,support)
            proof=json.loads((self.out/'ios-readiness.json').read_text());self.assertFalse(proof['capabilityProvenByFreshRegistry'])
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
                patch.object(host,'bind_listapps_toolchain',return_value=Mock()) as support, \
                patch.object(host,'preflight',side_effect=[None,readiness]) as preflight, \
                patch.object(motion,'startup',side_effect=launch_error) as launch, \
                patch.object(supervisor,'guarded_capture') as tour, self.assertRaises(ValueError) as got:
            motion.capture(self.root,self.root/'capture','ios',True)
        self.assertIs(got.exception,launch_error)
        self.assertEqual(preflight.call_count,2)
        self.assertEqual(preflight.call_args.args,(self.root/'capture',UDID,support.return_value))
        self.assertEqual(preflight.call_args.kwargs,{'stage':'tour'})
        launch.assert_called_once()
        tour.assert_not_called()
        self.assertIn('original native encoder rejection',(self.root/'capture'/'launch-error.txt').read_text())

    def test_capture_toolchain_failure_never_boots_or_installs(self):
        error=RuntimeError('Native simctl toolchain has no selected Xcode')
        with patch.dict(motion.os.environ,dict(GITHUB_ACTIONS='true',RUNNER_ENVIRONMENT='github-hosted',
                       SOURCE_SHA='x',RECIPE_SHA='x')), \
                patch.object(motion,'read',side_effect=lambda *a,**k:'' if 'diff' in a else 'x'), \
                patch.object(motion,'ios_launch_admission',return_value=(self.root/'Runner.app','f'*64,'a'*64)), \
                patch.object(host,'bind_listapps_toolchain',side_effect=error) as support, \
                patch.object(record,'create_device') as boot,patch.object(motion,'startup') as launch, \
                patch.object(supervisor,'guarded_capture') as tour,patch.object(motion,'HTTPServer') as server, \
                self.assertRaises(RuntimeError) as got:
            motion.capture(self.root,self.root/'preboot-failed','ios',True)
        self.assertIs(got.exception,error);support.assert_called_once_with(self.root/'preboot-failed')
        boot.assert_not_called();launch.assert_not_called();tour.assert_not_called();server.assert_not_called()
        self.assertIn('preboot-listapps-toolchain',(self.root/'preboot-failed'/'failure.txt').read_text())

    def test_capture_aborts_before_install_when_registry_unready(self):
        error=RuntimeError('Native simulator app registry not ready')
        with patch.dict(motion.os.environ,dict(GITHUB_ACTIONS='true',RUNNER_ENVIRONMENT='github-hosted',
                       SOURCE_SHA='x',RECIPE_SHA='x')), \
                patch.object(motion,'read',side_effect=lambda *a,**k:'' if 'diff' in a else 'x'), \
                patch.object(motion,'ios_launch_admission',return_value=(self.root/'Runner.app','f'*64,'a'*64)),patch.object(record,'create_device',return_value=(UDID,{})), \
                patch.object(motion,'AppleReview',return_value=Mock(failure=None)), \
                patch.object(motion,'HTTPServer'),patch.object(motion.threading,'Thread'), \
                patch.object(motion,'dispose_ios_capture') as dispose, \
                patch.object(host,'bind_listapps_toolchain',return_value=Mock()) as support, \
                patch.object(host,'preflight',side_effect=error) as preflight, \
                patch.object(motion,'startup') as launch, \
                patch.object(supervisor,'guarded_capture') as tour, self.assertRaises(RuntimeError) as got:
            motion.capture(self.root,self.root/'capture','ios',True)
        self.assertIs(got.exception,error)
        preflight.assert_called_once_with(self.root/'capture',UDID,support.return_value)
        launch.assert_not_called()
        tour.assert_not_called()
        dispose.assert_called_once()


if __name__=='__main__':unittest.main()
