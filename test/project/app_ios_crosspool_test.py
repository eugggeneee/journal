"""Readiness/process deadlines are synthetic tests, not native evidence."""
from contextlib import contextmanager
import json
from pathlib import Path
import subprocess
import sys
from types import SimpleNamespace
import unittest
from unittest.mock import patch,Mock

ROOT=Path(__file__).resolve().parents[2]
sys.path[:0]=[str(ROOT/'scripts/screenshots')]
import app_ios_crosspool as c


def runtime():
    return dict(identifier=c.RUNTIME,version='26.2',isAvailable=True,
                supportedDeviceTypes=[dict(identifier=c.DEVICE,name='iPhone 17')])


class CrossPoolTest(unittest.TestCase):
    def test_exact_metadata_positive_and_one_timeout_retry(self):
        now=[0.0];clock=lambda:now[0];calls=[]
        def read(cmd,t):
            calls.append((cmd,t));now[0]+=t
            if len(calls)==1:raise subprocess.TimeoutExpired(cmd,t)
            if cmd[-1]=='runtimes':return {'runtimes':[runtime()]}
            return {'devicetypes':[dict(identifier=c.DEVICE,name='iPhone 17')]}
        c.ready(clock=clock,read=read)
        self.assertEqual([x[0][-1] for x in calls],['runtimes','runtimes','devicetypes'])
        self.assertEqual([x[1] for x in calls],[240,240,120])
        def timeout(cmd,t):raise subprocess.TimeoutExpired(cmd,t)
        with self.assertRaises(subprocess.TimeoutExpired):c.ready(clock=lambda:0,read=timeout)
    def test_wrong_unavailable_or_malformed_runtime_never_replayed(self):
        for changed in (dict(runtime(),version='26.3'),dict(runtime(),isAvailable=False),
                        dict(runtime(),supportedDeviceTypes=[]),dict(runtime(),identifier='wrong')):
            call=Mock(return_value={'runtimes':[changed]})
            with self.assertRaises(ValueError):c.ready(clock=lambda:0,read=call)
            call.assert_called_once()
        bad=Mock(side_effect=[{'runtimes':[runtime()]},{'devicetypes':[]}])
        with self.assertRaises(ValueError):c.ready(clock=lambda:0,read=bad)
        self.assertEqual(bad.call_count,2)
    def test_exact_host_architecture_xcode_and_attempt(self):
        for label,(machine,arch) in c.HOSTS.items():
            with patch.object(c.platform,'system',return_value='Darwin'),patch.object(c.platform,'machine',return_value=machine),patch.dict(c.os.environ,{'JOURNAL_SHARD3_RUNNER':label,'RUNNER_ARCH':arch,'GITHUB_RUN_ATTEMPT':'1'}):
                with patch.object(c,'bounded',return_value=SimpleNamespace(stdout='Xcode 26.3\nBuild version 17C529\n')),patch.object(c,'ready') as ready:
                    c.verify_runner();ready.assert_called_once()
                with patch.dict(c.os.environ,{'RUNNER_ARCH':'wrong'}),self.assertRaises(ValueError):c.verify_runner()
                with patch.dict(c.os.environ,{'GITHUB_RUN_ATTEMPT':'2'}),self.assertRaises(ValueError):c.verify_runner()
                with patch.dict(c.os.environ,{'JOURNAL_SHARD3_RUNNER':'macos-latest'}),self.assertRaises(ValueError):c.verify_runner()
                with patch.object(c,'bounded',return_value=SimpleNamespace(stdout='Xcode 26.4\nBuild version other\n')),self.assertRaises(ValueError):c.verify_runner()
    def test_scoped_exact_argv_and_remaining_deadline(self):
        calls=[];now=[100.0]
        def invoke(args,**kwargs):
            calls.append((args,kwargs));return subprocess.CompletedProcess(args,0,b'data',None)
        adapter=c.Scoped(150,lambda:now[0],invoke)
        inv=['xcrun','simctl','list','--json']
        self.assertEqual(adapter.check_output(inv),b'data')
        self.assertIs(calls[0][0],inv);self.assertEqual(calls[0][1]['timeout'],50)
        shot=['xcrun','simctl','io','udid','screenshot','file']
        adapter.run(shot,timeout=25,check=True)
        self.assertEqual(calls[1][1]['timeout'],25)
        boot=['xcrun','simctl','bootstatus','udid','-b'];adapter.run(boot,timeout=720,check=True)
        self.assertEqual(calls[2][1]['timeout'],50)
        now[0]=200
        adapter.run(['xcrun','simctl','shutdown','udid'])
        self.assertEqual(calls[3][1]['timeout'],120)
        with self.assertRaises(ValueError):adapter.run(['xcrun','simctl','erase','all'])
        self.assertEqual(len(calls),4)
    def test_process_group_watchdog_is_bounded_and_real_output(self):
        output=c.bounded([sys.executable,'-c','print("actual output")'],timeout=3,text=True,stdout=subprocess.PIPE,check=True)
        self.assertEqual(output.stdout,'actual output\n')
        with self.assertRaises(subprocess.TimeoutExpired):
            c.bounded([sys.executable,'-c','import time;time.sleep(10)'],timeout=.1,check=True)
    def test_scoped_install_restores_module_refs_and_native_guard(self):
        prior=object()
        def guard(command,app,log,device,*,pristine,**kwargs):
            self.assertEqual(command[2],'--no-dds')
            raise subprocess.CalledProcessError(1,command)
        record=SimpleNamespace(__file__='/recipe/record.py',subprocess=prior,guarded_capture=guard)
        evidence=SimpleNamespace(__file__='/recipe/app_ios_evidence.py',subprocess=prior)
        @contextmanager
        def original(*args,**kwargs):yield
        with patch.object(c.importlib,'import_module',return_value=evidence):
            with c.install_scoped(original)(record,None,None,'weekday',999,clock=lambda:0):
                self.assertIs(record.subprocess,evidence.subprocess)
                cmd=['flutter','test','--no-pub','-d','device','integration_test/journal_screens_test.dart']
                with self.assertRaises(subprocess.CalledProcessError):
                    record.guarded_capture(cmd,'app','log','device',pristine=lambda:True,total_timeout=3600)
                with self.assertRaises(ValueError):
                    record.guarded_capture(cmd,'app','log','device',pristine=lambda:True,total_timeout=3600)
        self.assertIs(record.subprocess,prior);self.assertIs(evidence.subprocess,prior)
        self.assertIs(record.guarded_capture,guard)

if __name__=='__main__':unittest.main()
