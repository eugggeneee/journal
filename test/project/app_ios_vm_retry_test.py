"""Synthetic error logs exercise the retry gate, never count as native evidence."""
from contextlib import contextmanager
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path[:0]=[str(ROOT/'scripts/screenshots')]
import app_ios_vm_retry as r


def trace(app):
    target=app/'integration_test/journal_screens_test.dart'
    return (
        f'00:00 +0: loading {target}\n'
        'Running Xcode build...\n'
        'Xcode build done. 2097.3s\n'
        f'00:00 +0 -1: loading {target} [E]\n'
        f'  Failed to load "{target}": Connecting to the VM Service timed out.\n'
        '  package:flutter_tools/src/test/integration_test_device.dart 105:28  IntegrationTestTestDevice.start.<fn>\n'
        '  package:flutter_tools/src/test/integration_test_device.dart 99:9 IntegrationTestTestDevice.start\n'
        '00:00 +0 -1: Some tests failed.\n'
        f'Failing tests:\n  {target}: loading {target}\n'
    )


class RetryTest(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name);self.app=self.root/'app';self.app.mkdir()
        self.log=self.root/'capture-portrait.log'
        self.command=['flutter','test','--no-pub','-d','first','--reporter','expanded',
                      '--dart-define=JOURNAL_CLOCK=2026-11-18T08:10:00Z',
                      'integration_test/journal_screens_test.dart']
        self.error=subprocess.CalledProcessError(1,self.command)
        self.log.write_text(trace(self.app))
    def gate(self,pristine=lambda:True):
        return r.launch_failure(self.error,self.command,self.log,self.app,pristine)
    def test_exact_initial_connect_failure_only(self):
        self.assertTrue(self.gate())
        self.assertFalse(self.gate(lambda:False))
        for edit in [
            lambda s:s.replace('2097.3s','bad'),
            lambda s:s.replace('Connecting to the VM Service timed out.','Timeout elsewhere'),
            lambda s:s.replace('105:28','106:29'),
            lambda s:s+'JOURNAL_DART_STARTED\n',
            lambda s:s+'00:00 +0: first scenario\n',
            lambda s:s+'Error: application assertion\n',
            lambda s:s+'Finding the correct isolate with the integration test service extension\n',
            lambda s:s+'[E]\n',
            lambda s:s+'Expected: actual source\n',
            lambda s:s.replace('00:00 +0: loading','00:01 +1: loading'),
        ]:
            with self.subTest(edit=edit):
                self.log.write_text(edit(trace(self.app)))
                self.assertFalse(self.gate())
        self.log.write_text(trace(self.app));self.error.returncode=2
        self.assertFalse(self.gate())
    def execution(self,*,phase='weekday',remaining=5000,callback=False,frame=False,receipt=False,
                  deleted=True,fail_second=False,change_command=False):
        calls=[];receipt_path=self.root/'installed.json';output=self.root/'images'
        def real_guard(command,app,log,device,*,pristine,**kwargs):
            calls.append((list(command),device,log.name))
            if len(calls)==1:
                log.write_text(trace(app))
                if frame:(output/'frame.png').write_bytes(b'fake-test-frame')
                if receipt:receipt_path.write_text('{}')
                raise subprocess.CalledProcessError(1,command)
            if fail_second:raise subprocess.CalledProcessError(1,command)
        def record_capture(app,output):
            output.mkdir(exist_ok=True);(output/'device.json').write_text('{}')
            command=list(self.command)
            if calls:command[4]='second'
            if calls and change_command:command[-2]='--dart-define=JOURNAL_CLOCK=wrong'
            record.guarded_capture(command,app,self.log,command[4],pristine=lambda:not(callback and len(calls)==1),
                                    total_timeout=3600)
        record=SimpleNamespace(capture=record_capture,guarded_capture=real_guard)
        @contextmanager
        def original(*args,**kwargs):yield
        retry=r.install_retry(original)
        error=None
        with patch.dict(r.os.environ,{'JOURNAL_APP_DEVICE_RECEIPT':str(receipt_path)}),patch.object(r,'deleted_device',return_value=deleted):
            try:
                with retry(record,None,None,phase,remaining,clock=lambda:0):
                    record.capture(self.app,output)
            except (subprocess.CalledProcessError,ValueError) as e:error=e
        self.assertIs(record.capture,record_capture);self.assertIs(record.guarded_capture,real_guard)
        return calls,error,output
    def test_fresh_arm_simulator_and_canonical_flag(self):
        calls,error,output=self.execution()
        self.assertIsNone(error);self.assertEqual(len(calls),2)
        cmd,device,name=calls[1]
        self.assertEqual(device,'second');self.assertEqual(cmd[:3],['flutter','test','--no-dds'])
        self.assertEqual(cmd[3:5],['--no-pub','-d']);self.assertEqual(cmd[6:],self.command[5:])
        self.assertEqual(name,'capture-portrait-no-dds.log')
        self.assertTrue(output.with_name('images-failed-launch').is_dir())
    def test_never_retry_after_evidence_or_later_phase(self):
        for opts in ({'phase':'saturday'},{'callback':True},{'frame':True},{'receipt':True},
                     {'deleted':False},{'remaining':719}):
            with self.subTest(opts=opts):
                calls,error,output=self.execution(**opts)
                self.assertIsNotNone(error);self.assertEqual(len(calls),1)
                # Isolate mocked evidence for each case.
                import shutil
                shutil.rmtree(output);(self.root/'installed.json').unlink(missing_ok=True)
    def test_second_failure_final(self):
        calls,error,_=self.execution(fail_second=True)
        self.assertIsNotNone(error);self.assertEqual(len(calls),2)
    def test_command_drift_rejected(self):
        calls,error,_=self.execution(change_command=True)
        self.assertIsNotNone(error);self.assertEqual(len(calls),1)
    def test_runtime_requires_exact_positive_arm_inventory(self):
        runtime={'identifier':'com.apple.CoreSimulator.SimRuntime.iOS-26-2','version':'26.2',
                 'isAvailable':True,'supportedDeviceTypes':[{'name':'iPhone 17'}]}
        with patch.object(r.platform,'system',return_value='Darwin'),patch.object(r.platform,'machine',return_value='arm64'),patch.dict(r.os.environ,{'RUNNER_ARCH':'ARM64','GITHUB_RUN_ATTEMPT':'1'}):
            with patch.object(r.subprocess,'check_output',return_value=json.dumps({'runtimes':[runtime]})):
                r.verify_runner()
            for field,value in [('isAvailable',False),('version','26.3'),('supportedDeviceTypes',[{'name':'iPhone 16'}])]:
                wrong=dict(runtime,**{field:value})
                with patch.object(r.subprocess,'check_output',return_value=json.dumps({'runtimes':[wrong]})),self.assertRaises(ValueError):
                    r.verify_runner()
            with patch.dict(r.os.environ,{'GITHUB_RUN_ATTEMPT':'2'}),self.assertRaises(ValueError):r.verify_runner()


if __name__=='__main__':unittest.main()
