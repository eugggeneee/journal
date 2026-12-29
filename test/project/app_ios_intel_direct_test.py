"""Test direct transport without substituting native tests or screenshots."""
from contextlib import contextmanager
import json
from pathlib import Path
import subprocess
import sys
from types import SimpleNamespace
import unittest
from unittest.mock import Mock,patch

ROOT=Path(__file__).resolve().parents[2]
sys.path[:0]=[str(ROOT/'scripts/screenshots')]
import app_ios_intel_direct as d


class IntelDirectTest(unittest.TestCase):
    def setUp(self):
        self.command=['flutter','test','--no-pub','-d','device','--reporter','expanded',
                      '--dart-define=JOURNAL_VERSION=1.1.1-beta.27',
                      '--dart-define=JOURNAL_CLOCK=2026-11-18T08:10:00Z',
                      '--dart-define=JOURNAL_ARTWORK_VARIANT=0',
                      'integration_test/journal_screens_test.dart']

    def test_only_canonical_direct_transport_changes(self):
        direct=d.direct_command(self.command,'device')
        self.assertEqual(direct,self.command[:2]+['--no-dds']+self.command[2:])
        self.assertEqual(self.command[:3],['flutter','test','--no-pub'])
        for cmd,device in [
            (self.command,'wrong'),(self.command[:2]+['--verbose']+self.command[2:],'device'),
            (self.command[:-1]+['integration_test/wrong_test.dart'],'device'),
            (self.command[:-1]+['--dds',self.command[-1]],'device'),
            (self.command[:-1]+['--no-dds',self.command[-1]],'device'),
            (self.command[:-1]+['--disable-dds',self.command[-1]],'device'),
        ]:
            with self.subTest(cmd=cmd,device=device),self.assertRaises(ValueError):d.direct_command(cmd,device)

    def test_all_three_initial_native_sessions_keep_original_limits_and_no_replay(self):
        calls=[];installs=[]
        def original_guard(command,app,log,device,*,pristine,**kwargs):
            calls.append((command,app,log,device,kwargs))
            self.assertTrue(pristine())
        record=SimpleNamespace(guarded_capture=original_guard)
        @contextmanager
        def original_install(record,supervisor,state,phase,global_deadline,**kwargs):
            installs.append((record,supervisor,state,phase,global_deadline,kwargs['clock']))
            yield
        clock=lambda:123
        for phase in ('weekday','saturday','sunday'):
            with d.install_direct(original_install)(record,'supervisor','state',phase,999,clock=clock):
                record.guarded_capture(self.command,'app','log','device',pristine=lambda:True,total_timeout=3600)
                with self.assertRaisesRegex(ValueError,'already started'):
                    record.guarded_capture(self.command,'app','log','device',pristine=lambda:True,total_timeout=3600)
            self.assertIs(record.guarded_capture,original_guard)
        self.assertEqual([x[3] for x in installs],['weekday','saturday','sunday'])
        self.assertTrue(all(x[4:]==(999,clock) for x in installs))
        self.assertEqual(len(calls),3)
        self.assertTrue(all(x[0]==d.direct_command(self.command,'device') for x in calls))
        self.assertEqual([x[4]['total_timeout'] for x in calls],[90*60,45*60,45*60])

    def test_no_retry_after_native_error_or_callback(self):
        calls=[]
        def original_guard(command,*args,**kwargs):
            calls.append(command);raise subprocess.CalledProcessError(1,command)
        record=SimpleNamespace(guarded_capture=original_guard)
        @contextmanager
        def original(*args,**kwargs):yield
        with d.install_direct(original)(record,None,None,'weekday',999):
            with self.assertRaisesRegex(ValueError,'not a replay'):
                record.guarded_capture(self.command,'app','log','device',pristine=lambda:False)
            with self.assertRaises(subprocess.CalledProcessError):
                record.guarded_capture(self.command,'app','log','device',pristine=lambda:True,total_timeout=3600)
            with self.assertRaises(ValueError):
                record.guarded_capture(self.command,'app','log','device',pristine=lambda:True,total_timeout=3600)
        self.assertEqual(len(calls),1);self.assertIs(record.guarded_capture,original_guard)

    def test_actual_spm_guard_intersects_new_ceiling_with_global_deadline(self):
        spm=d.phase_capture.spm
        now=[0.0];clock=lambda:now[0]
        sup=SimpleNamespace(reviewed_sdk=Mock(return_value=True),project_ready=Mock(return_value=True),prewarm=Mock())
        state=SimpleNamespace(observe=Mock())
        calls=[]
        def original_guard(command,app,log,device,*,pristine,total_timeout):
            calls.append(total_timeout)
            self.assertEqual(command,d.direct_command(self.command,'device'))
            now[0]=2000
        record=SimpleNamespace(guarded_capture=original_guard)
        with patch.object(spm,'PHASE_BUDGETS',dict(d.PHASE_SECONDS)),patch.object(spm.platform,'system',return_value='Darwin'),patch.object(spm,'plugin_manifest',return_value=spm.FILE_PICKER_SHA):
            with d.install_direct(spm.install_guard)(record,sup,state,'weekday',2000,clock=clock):
                now[0]=100
                with self.assertRaisesRegex(ValueError,'exceeded its wall-clock budget'):
                    record.guarded_capture(self.command,Path('/app'),Path('/log'),'device',pristine=lambda:True,total_timeout=3600)
                with self.assertRaisesRegex(ValueError,'not a replay'):
                    record.guarded_capture(self.command,Path('/app'),Path('/log'),'device',pristine=lambda:True,total_timeout=3600)
        self.assertEqual(calls,[1900])
        self.assertIs(record.guarded_capture,original_guard)

    def test_exact_intel_architecture_xcode_and_runtime_only(self):
        runtime={'identifier':'com.apple.CoreSimulator.SimRuntime.iOS-26-2','version':'26.2',
                 'isAvailable':True,'supportedDeviceTypes':[{'name':'iPhone 17'}]}
        with patch.object(d.platform,'system',return_value='Darwin'),patch.object(d.platform,'machine',return_value='x86_64'),patch.dict(d.os.environ,{'RUNNER_ARCH':'X64','GITHUB_RUN_ATTEMPT':'1'}):
            exact=['Xcode 26.3\nBuild version 17C529\n',json.dumps({'runtimes':[runtime]})]
            with patch.object(d.subprocess,'check_output',side_effect=exact):d.verify_runner()
            with patch.object(d.subprocess,'check_output',return_value='Xcode 27\nBuild version other\n'),self.assertRaises(ValueError):d.verify_runner()
            with patch.object(d.subprocess,'check_output',side_effect=[exact[0],json.dumps({'runtimes':[dict(runtime,isAvailable=False)]})]),self.assertRaises(ValueError):d.verify_runner()
            with patch.dict(d.os.environ,{'RUNNER_ARCH':'ARM64'}),self.assertRaises(ValueError):d.verify_runner()
            with patch.dict(d.os.environ,{'GITHUB_RUN_ATTEMPT':'2'}),self.assertRaises(ValueError):d.verify_runner()

    def test_entry_point_keeps_original_phase_capture_and_restores_guard(self):
        original=d.phase_capture.spm.install_guard
        phases=d.phase_capture.spm.PHASE_BUDGETS
        global_seconds=d.phase_capture.spm.GLOBAL_CAPTURE_BUDGET
        def actual_main():
            self.assertIsNot(d.phase_capture.spm.install_guard,original)
            self.assertEqual(d.phase_capture.spm.PHASE_BUDGETS,{'weekday':5400,'saturday':2700,'sunday':2700})
            self.assertEqual(d.phase_capture.spm.GLOBAL_CAPTURE_BUDGET,9600)
            self.assertEqual(d.WORKFLOW_MINUTES*60-d.GLOBAL_SECONDS,30*60)
        with patch.object(d,'verify_runner') as verify,patch.object(d.phase_capture,'main',side_effect=actual_main) as native:
            d.main()
            verify.assert_called_once();native.assert_called_once()
        self.assertIs(d.phase_capture.spm.install_guard,original)
        self.assertIs(d.phase_capture.spm.PHASE_BUDGETS,phases)
        self.assertEqual(d.phase_capture.spm.GLOBAL_CAPTURE_BUDGET,global_seconds)

if __name__=='__main__':unittest.main()
