"""Synthetic host/entrypoint tests; no simulated native artifact is published."""
from pathlib import Path
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'scripts/screenshots'))
import app_ios_intel_smoke as smoke
import app_ios_run as runner
import app_ios_evidence as evidence
import ios_capture_supervisor as supervisor
import record

DEVICE = 'AB3C8B90-6A53-470E-8D37-8AC13060EA71'
COMMAND = ['flutter','test','--no-pub','-d',DEVICE,'--reporter','expanded',
           '--dart-define=JOURNAL_VERSION=1.1.1-beta.27',
           '--dart-define=JOURNAL_CLOCK=2026-11-18T08:10:00Z',
           '--dart-define=JOURNAL_ARTWORK_VARIANT=0','integration_test/journal_screens_test.dart']
SETTINGS = '''Build settings for action build and target Runner:
    CONFIGURATION = Debug
    PLATFORM_NAME = iphonesimulator
    PRODUCT_BUNDLE_IDENTIFIER = eugggeneee.journal
    TARGET_BUILD_DIR = /tmp/journal/build/ios/Debug-iphonesimulator
'''


class IntelSmokeTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.app = self.root/'app'
        self.output = self.root/'native/portrait'
        self.receipt = self.root/'ios-session-receipt.json'
        self.env = dict(TAG=smoke.TAG,SOURCE_SHA=smoke.SOURCE,CAPTURE_RUNNER=smoke.RUNNER,
                        CAPTURE_PROFILE='portrait',SMOKE='true',RUNNER_ARCH='X64',
                        JOURNAL_APP_DEVICE_RECEIPT=str(self.receipt),RECIPE_SHA='a'*40,RELEASE_KEY='b'*64)

    def test_select_only_exact_beta_intel_portrait_smoke(self):
        with patch.dict(smoke.os.environ,self.env,clear=True):
            self.assertTrue(smoke.selected(True,'portrait'))
            self.assertFalse(smoke.selected(False,'portrait'))
            self.assertFalse(smoke.selected(True,'ipad'))
            for variable,value in [('TAG','v1.1.1-beta.28'),('CAPTURE_RUNNER','macos-15')]:
                with patch.dict(smoke.os.environ,{variable:value}):
                    self.assertFalse(smoke.selected(True,'portrait'))

    def test_actual_runner_capture_entrypoint_keeps_original_smoke_harness_and_seal(self):
        for label,script in [(smoke.RUNNER,'app_ios_intel_smoke.py'),('macos-15','record.py')]:
            harness = self.app/'integration_test/journal_screens_test.dart'
            harness.parent.mkdir(parents=True,exist_ok=True)
            harness.write_text("const bool.fromEnvironment('JOURNAL_APP_SMOKE')\n")
            args = SimpleNamespace(app=self.app,output=self.root/'sealed',work=self.output.parent,
                                   profile='portrait',smoke=True)
            def run(command,check):
                self.assertEqual(command,[sys.executable,str(runner.TOOL/script),str(self.app),str(self.output)])
                self.assertTrue(check)
                self.assertEqual(harness.read_text(),'true\n')
                self.assertEqual(runner.os.environ['JOURNAL_APP_DEVICE_RECEIPT'],str(self.receipt))
                self.output.mkdir(parents=True,exist_ok=True)
                self.receipt.write_text('synthetic test marker, not actual native evidence')
            with patch.dict(runner.os.environ,{**self.env,'CAPTURE_RUNNER':label},clear=True), \
                 patch.object(runner.subprocess,'run',side_effect=run) as invoke, \
                 patch.object(runner,'identity',return_value={'identity':'test'}) as identity, \
                 patch.object(runner,'seal') as seal:
                runner.capture(args)
                invoke.assert_called_once()
                identity.assert_called_once_with(smoke.TAG,smoke.SOURCE,'a'*40,'b'*64,'portrait',True)
                seal.assert_called_once_with(self.output,args.output/runner.DIRS['portrait'],self.app,{'identity':'test'})
                self.assertEqual((self.output/'proof.json').read_text(),self.receipt.read_text())

    def test_exact_context_and_refuse_wrong_host_source_or_stale_session(self):
        with patch.dict(smoke.os.environ,self.env,clear=True), \
             patch.object(smoke.platform,'system',return_value='Darwin'), \
             patch.object(smoke.platform,'machine',return_value='x86_64'), \
             patch.object(smoke.subprocess,'check_output',return_value=smoke.SOURCE+'\n') as git, \
             patch.object(smoke,'bounded',return_value=SimpleNamespace(stdout='Xcode 26.3\nBuild version 17C529\n')) as xcode:
            smoke.verify_context(self.app,self.output)
            git.assert_called_once_with(['git','-C',str(self.app),'rev-parse','HEAD'],timeout=30,text=True)
            self.assertEqual(xcode.call_args.args[0],['xcodebuild','-version'])
            for key,val in [('SOURCE_SHA','bad'),('RUNNER_ARCH','ARM64'),('SMOKE','false'),
                            ('CAPTURE_PROFILE','ipad'),('CAPTURE_RUNNER','macos-15'),
                            ('JOURNAL_APP_DEVICE_RECEIPT',str(self.root/'wrong.json'))]:
                with patch.dict(smoke.os.environ,{key:val}),self.assertRaises(ValueError):
                    smoke.verify_context(self.app,self.output)
            git.return_value='wrong-source'
            with self.assertRaises(ValueError): smoke.verify_context(self.app,self.output)
            git.return_value=smoke.SOURCE
            xcode.return_value=SimpleNamespace(stdout='Xcode 26.4\nBuild version other\n')
            with self.assertRaises(ValueError): smoke.verify_context(self.app,self.output)
            self.receipt.touch()
            with self.assertRaises(ValueError): smoke.verify_context(self.app,self.output)

    def exercise(self, *, retry=False, callback=False, launch_error=False):
        now = [0.0]
        clock = lambda:now[0]
        # Real supervisor/guard code, synthetic Xcode output/time only.
        observed, launched = [], []
        state = Mock()
        state.retry_used = False
        original_record,original_evidence,original_guard = record.subprocess,evidence.subprocess,record.guarded_capture
        def native(command,cwd,log,limit):
            observed.append((command,cwd,log,limit))
            if command[-1]=='-resolvePackageDependencies':
                if retry and len(observed)==1:
                    now[0]+=480
                    raise subprocess.TimeoutExpired(command,limit)
                return 'resolved'
            return SETTINGS
        def launch(command,app,log,**kwargs):
            launched.append(command)
            self.assertEqual(command,[*COMMAND[:2],'--no-dds',*COMMAND[2:]])
            self.assertLessEqual(kwargs['total_timeout'],smoke.RECORDER_SECONDS)
            if launch_error: raise subprocess.CalledProcessError(1,command)
        def capture(app,output):
            self.assertIs(record.subprocess,evidence.subprocess)
            self.assertIsInstance(record.subprocess,smoke.Scoped)
            record.guarded_capture(COMMAND,app,self.root/'capture.log',DEVICE,
                                   pristine=lambda:not callback,total_timeout=3600)
        with patch.object(smoke,'verify_context'),patch.object(smoke,'ready'), \
             patch.object(supervisor,'reviewed_sdk',return_value=True), \
             patch.object(supervisor,'project_ready',return_value=True), \
             patch.object(supervisor.platform,'system',return_value='Darwin'), \
             patch.object(supervisor.platform,'machine',return_value='x86_64'), \
             patch.object(smoke.spm,'PinState',return_value=state), \
             patch.object(smoke.spm,'plugin_manifest'), \
             patch.object(supervisor,'run_native_command',side_effect=native), \
             patch.object(supervisor,'run_capture',side_effect=launch), \
             patch.object(record,'capture',side_effect=capture):
            if callback or launch_error:
                with self.assertRaises((ValueError,subprocess.CalledProcessError)):
                    smoke.capture(self.app,self.output,clock=clock)
            else:
                smoke.capture(self.app,self.output,clock=clock)
                self.assertTrue(any(c.kwargs.get('complete') is True for c in state.observe.call_args_list))
        self.assertIs(record.subprocess,original_record)
        self.assertIs(evidence.subprocess,original_evidence)
        self.assertIs(record.guarded_capture,original_guard)
        return observed,launched

    def test_real_guard_480s_first_resolve_and_direct_first_launch(self):
        observed,launched = self.exercise()
        self.assertEqual([x[-1] for x in observed],[480,300])
        self.assertEqual(len(launched),1)

    def test_real_guard_only_one_exact_prewarm_timeout_repeat(self):
        observed,launched = self.exercise(retry=True)
        self.assertEqual([x[-1] for x in observed],[480,300,300])
        self.assertEqual(observed[0][:2],observed[1][:2])
        self.assertNotEqual(observed[0][2],observed[1][2])
        self.assertEqual(len(launched),1)

    def test_no_retry_after_callback_or_actual_application_failure(self):
        observed,launched = self.exercise(callback=True)
        self.assertEqual((observed,launched),([],[]))
        observed,launched = self.exercise(launch_error=True)
        self.assertEqual(len(observed),2)
        self.assertEqual(len(launched),1)


if __name__ == '__main__':
    unittest.main()
