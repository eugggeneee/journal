"""Portable host checks; fixtures below are not iPhone capture evidence."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import signal
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/video'))
import motion_review as motion
import app_ios_evidence as evidence
import ios_capture_supervisor as supervisor

UDID='A0015C4A-EA67-4FBD-9A6A-5DC37376CDF2'


class IOSMotionInstall(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.app=Path(tmp.name)
        self.bundle=self.app/'Installed.app'
        self.receipt=self.app/'installed.json'
        self.kernel=self.bundle/motion.IOS_KERNEL
        self.kernel.parent.mkdir(parents=True)
        self.kernel.write_bytes(b'host test only')
        (self.bundle/'Runner').write_bytes(b'executable fixture')
        (self.bundle/'Info.plist').write_bytes(plistlib.dumps(
            dict(CFBundleExecutable='Runner',CFBundleIdentifier=motion.PACKAGE_ID)))
        (self.app/motion.TARGET).parent.mkdir(parents=True)
        (self.app/motion.TARGET).write_text('test fixture')
        self.env=patch.dict(os.environ,dict(JOURNAL_APP_DEVICE_RECEIPT=str(self.receipt),
                            TAG='',SOURCE_SHA='a'*40,RECIPE_SHA='b'*40),clear=True)
        self.env.start()
        self.addCleanup(self.env.stop)
        self.time=200
        self.calls=[]
        self.device=dict(state='Booted',udid=UDID,deviceTypeIdentifier=motion.IOS_TYPE)
        self.model=dict(identifier=motion.IOS_TYPE,name='iPhone 17')

    def query(self,args,**kwargs):
        self.calls.append((args,kwargs['timeout']))
        self.time+=2
        if args==['xcrun','simctl','list','devices','--json']:
            return json.dumps({'devices':{motion.IOS_RUNTIME:[self.device]}})
        if args==['xcrun','simctl','list','devicetypes','--json']:
            return json.dumps({'devicetypes':[self.model]})
        if args==['xcrun','simctl','get_app_container',UDID,motion.PACKAGE_ID,'app']:
            return str(self.bundle)+'\n'
        if args==['git','show','HEAD:pubspec.lock'] and kwargs.get('cwd')==self.app:
            return b'locked'
        self.fail('Unexpected command '+repr(args))

    def test_inventory_before_tour_install_only_on_live_callback_then_verify(self):
        with patch.object(evidence.time,'monotonic',side_effect=lambda:self.time), \
                patch.object(evidence.subprocess,'check_output',side_effect=self.query):
            live=evidence.motion_observer(UDID,self.app)
            self.assertEqual([x[-1] for x in self.calls],[45,43])
            self.assertFalse(self.receipt.exists())
            self.time+=1000  # Building the tour is not part of callback time.
            live()
            self.assertEqual([x[-1] for x in self.calls],[45,43,35,33])
            live()
            self.assertEqual(len(self.calls),4)
        receipt=json.loads(self.receipt.read_text())
        built=hashlib.sha256(self.kernel.read_bytes()).hexdigest()
        motion.verify_ios_tour_kernel(receipt,UDID,built)
        for actual,device,kernel in [
            (receipt,'wrong',built),(dict(receipt,runtime='26.3'),UDID,built),
            (dict(receipt,deviceType='iPad'),UDID,built),(receipt,UDID,'f'*64),
            (dict(receipt,installedSHA256={}),UDID,built),
            (dict(receipt,installedSHA256={motion.IOS_KERNEL:None}),UDID,None)]:
            with self.subTest(device=device,kernel=kernel),self.assertRaises(ValueError):
                motion.verify_ios_tour_kernel(actual,device,kernel)

    def test_no_late_container_or_partial_receipt_after_lookup_timeout(self):
        def slow(args,**kwargs):
            if 'get_app_container' in args:
                raise subprocess.TimeoutExpired(args,kwargs['timeout'])
            return self.query(args,**kwargs)
        with patch.object(evidence.time,'monotonic',side_effect=lambda:self.time), \
                patch.object(evidence.subprocess,'check_output',side_effect=slow) as run:
            live=evidence.motion_observer(UDID,self.app)
            with self.assertRaises(subprocess.TimeoutExpired):
                live()
            self.assertEqual(run.call_count,3)
            self.assertFalse(self.receipt.exists())

    def test_slow_local_hash_or_expired_metadata_cannot_publish(self):
        def too_late(args,**kwargs):
            result=self.query(args,**kwargs)
            self.time+=40
            return result
        with patch.object(evidence.time,'monotonic',side_effect=lambda:self.time), \
                patch.object(evidence.subprocess,'check_output',side_effect=self.query) as run:
            live=evidence.motion_observer(UDID,self.app)
            run.side_effect=too_late
            with self.assertRaises(subprocess.TimeoutExpired):
                live()
            self.assertEqual(run.call_count,3)
            self.assertFalse(self.receipt.exists())
            run.side_effect=self.query
            digest=evidence.digest
            def slow_digest(path):
                self.time+=40
                return digest(path)
            with patch.object(evidence,'digest',side_effect=slow_digest),self.assertRaises(TimeoutError):
                live()
            self.assertFalse(self.receipt.exists())

    def test_does_not_read_app_data_or_use_an_unbooted_or_ambiguous_device(self):
        self.device['state']='Shutdown'
        with patch.object(evidence.subprocess,'check_output',side_effect=self.query):
            with self.assertRaisesRegex(ValueError,'booted'):
                evidence.motion_observer(UDID,self.app)
        self.device['state']='Booted'
        data=self.app/'data'
        with patch.object(evidence.subprocess,'check_output',side_effect=self.query) as run:
            live=evidence.motion_observer(UDID,self.app)
            run.side_effect=lambda *a,**k:str(data)
            with self.assertRaisesRegex(ValueError,'app bundle'):
                live()
        self.assertFalse(self.receipt.exists())

    def test_group_exit_waits_for_live_members_not_zombies_or_other_groups(self):
        leader=Mock(pid=321)
        leader.returncode=None
        leader.wait.return_value=-signal.SIGKILL
        with patch.object(supervisor.os,'killpg') as kill, \
                patch.object(supervisor.subprocess,'check_output',
                             side_effect=['321 D\n999 R\n','321 Z\n999 R\n']) as ps, \
                patch.object(supervisor.time,'sleep'):
            supervisor.stop_process(leader,force_group=True)
        kill.assert_called_once_with(321,signal.SIGKILL)
        self.assertEqual(ps.call_count,2)
        for command in ps.call_args_list:
            self.assertEqual(command.args[0],['ps','-ax','-o','pgid=','-o','stat='])
            self.assertGreater(command.kwargs['timeout'],0)
            self.assertLessEqual(command.kwargs['timeout'],10)

    def test_group_exit_unconfirmed_or_malformed_never_allows_recovery(self):
        leader=Mock(pid=321)
        leader.returncode=-signal.SIGKILL
        with patch.object(supervisor.os,'killpg') as kill, \
                patch.object(supervisor.subprocess,'check_output',return_value='321 D\n999 S\n'), \
                patch.object(supervisor.time,'monotonic',side_effect=[0,1,11]), \
                patch.object(supervisor.time,'sleep'), \
                self.assertRaisesRegex(RuntimeError,'process group'):
            supervisor.stop_process(leader,force_group=True)
        kill.assert_not_called()
        leader.wait.assert_not_called()
        for bad in ('','unknown status\n','321\n'):
            with self.subTest(bad=bad),patch.object(supervisor.os,'killpg'), \
                    patch.object(supervisor.subprocess,'check_output',return_value=bad), \
                    self.assertRaisesRegex(RuntimeError,'process group'):
                supervisor.stop_process(leader,force_group=True)

    def test_reaped_leader_is_not_a_signal_target_again(self):
        leader=Mock(pid=321)
        leader.returncode=1
        with patch.object(supervisor.os,'killpg') as kill, \
                patch.object(supervisor.subprocess,'check_output',return_value='321 Z\n999 S\n'):
            supervisor.stop_process(leader,force_group=True)
        kill.assert_not_called()
        leader.wait.assert_not_called()

    @unittest.skipUnless(os.name=='posix','POSIX process groups')
    def test_real_build_descendant_releases_database_and_outside_group_survives(self):
        import fcntl
        db=self.app/'build.db'
        child="import fcntl,sys,time;f=open(sys.argv[1],'a');fcntl.flock(f,fcntl.LOCK_EX);print('locked',flush=True);time.sleep(30)"
        parent="import subprocess,sys,time;subprocess.Popen([sys.executable,'-c',sys.argv[1],sys.argv[2]]);time.sleep(30)"
        command=[sys.executable,'-c',parent,child,str(db)]
        with subprocess.Popen([sys.executable,'-c','import sys; sys.stdin.read()'],
                              stdin=subprocess.PIPE,start_new_session=True) as outside:
            try:
                with self.assertRaises(subprocess.TimeoutExpired):
                    supervisor.run_native_command(command,self.app,self.app/'build.log',1)
                self.assertIn('locked',(self.app/'build.log').read_text())
                with db.open() as f:
                    fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB)
                self.assertIsNone(outside.poll())
            finally:
                outside.communicate(b'',timeout=5)


if __name__=='__main__':
    unittest.main()
