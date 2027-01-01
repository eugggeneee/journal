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

    def test_inventory_before_tour_install_only_on_live_handshake_and_seal_matching_callback(self):
        with patch.object(evidence.time,'monotonic',side_effect=lambda:self.time), \
                patch.object(evidence.subprocess,'check_output',side_effect=self.query):
            live=evidence.motion_observer(UDID,self.app)
            self.assertEqual([x[-1] for x in self.calls],[45,43])
            self.assertFalse(live.started)
            self.assertFalse(self.receipt.exists())
            self.time+=1000  # Building the tour is not part of the authority budget.
            live.begin(44)
            self.assertIsNone(live.failure_diagnostic())
            self.assertTrue(live.started)
            self.assertEqual([x[-1] for x in self.calls],[45,43,35,33])
            self.assertFalse(self.receipt.exists())  # Still only provisional.
            self.time+=1000  # The query has completed; fixture/rendering follows.
            live(44)
            live(44)
            self.assertEqual(len(self.calls),4)
        receipt=json.loads(self.receipt.read_text())
        built=hashlib.sha256(self.kernel.read_bytes()).hexdigest()
        motion.verify_ios_tour_kernel(receipt,UDID,built,pid=44)
        self.assertEqual(receipt['livePID'],44)
        self.assertEqual(receipt['method'],evidence.MOTION_METHOD)
        self.assertEqual((receipt['sourceSHA'],receipt['recipeSHA']),('a'*40,'b'*40))
        for actual,device,kernel,pid in [
            (receipt,'wrong',built,44),(dict(receipt,runtime='26.3'),UDID,built,44),
            (dict(receipt,deviceType='iPad'),UDID,built,44),(receipt,UDID,'f'*64,44),
            (dict(receipt,installedSHA256={}),UDID,built,44),
            (dict(receipt,installedSHA256={motion.IOS_KERNEL:None}),UDID,None,44),
            (receipt,UDID,built,45),(dict(receipt,livePID=None),UDID,built,44),
            (dict(receipt,method='old launch install'),UDID,built,44)]:
            with self.subTest(device=device,kernel=kernel,pid=pid),self.assertRaises(ValueError):
                motion.verify_ios_tour_kernel(actual,device,kernel,pid=pid)

    def test_no_late_container_or_partial_receipt_after_lookup_timeout(self):
        def slow(args,**kwargs):
            if 'get_app_container' in args:
                raise subprocess.TimeoutExpired(args,kwargs['timeout'])
            return self.query(args,**kwargs)
        with patch.object(evidence.time,'monotonic',side_effect=lambda:self.time), \
                patch.object(evidence.subprocess,'check_output',side_effect=slow) as run:
            live=evidence.motion_observer(UDID,self.app)
            with self.assertRaises(subprocess.TimeoutExpired):
                live.begin(44)
            self.assertTrue(live.started)
            self.assertEqual(run.call_count,3)
            with self.assertRaises(ValueError):
                live(44)
            with self.assertRaises(ValueError):
                live.begin(44)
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
                live.begin(44)
            self.assertEqual(run.call_count,3)
            self.assertFalse(self.receipt.exists())
            run.side_effect=self.query
            # A separate observer models a new native run, never retry the old.
            live=evidence.motion_observer(UDID,self.app)
            digest=evidence.digest
            def slow_digest(path):
                self.time+=40
                return digest(path)
            with patch.object(evidence,'digest',side_effect=slow_digest),self.assertRaises(TimeoutError):
                live.begin(45)
            self.assertFalse(self.receipt.exists())

    def test_failed_observation_diagnostics_distinguish_cumulative_hash_and_query_deadlines(self):
        digest=evidence.digest
        def slow_kernel(path):
            self.time += 40 if path==self.kernel else 1
            return digest(path)
        with patch.object(evidence.time,'monotonic',side_effect=lambda:self.time), \
                patch.object(evidence.subprocess,'check_output',side_effect=self.query), \
                patch.object(evidence,'digest',side_effect=slow_kernel):
            live=evidence.motion_observer(UDID,self.app)
            self.assertIsNone(live.failure_diagnostic())
            with self.assertRaisesRegex(TimeoutError,'exceeded native lookup budget'):
                live.begin(44)
            report=live.failure_diagnostic()
            self.assertEqual(report['deadlineSeconds'],35)
            self.assertEqual(report['livePID'],44)
            self.assertEqual(report['error'],'TimeoutError')
            self.assertGreater(report['elapsedSeconds'],35)
            stages={r['stage']:r for r in report['stages']}
            self.assertEqual(stages['get-app-container']['durationSeconds'],2)
            self.assertEqual(stages['source-lock-git']['durationSeconds'],2)
            self.assertEqual(stages['installed-kernel-hash']['durationSeconds'],40)
            self.assertEqual(stages['installed-kernel-hash']['status'],'returned')
            self.assertEqual(stages['verify-deadline']['error'],'TimeoutError')
            self.assertEqual([x[-1] for x in self.calls],[45,43,35,33])
            self.assertFalse(self.receipt.exists())
            self.assertNotIn(str(self.bundle),json.dumps(report))
        def timed_query(args,**kwargs):
            if 'get_app_container' in args:
                self.time+=kwargs['timeout']
                raise subprocess.TimeoutExpired(args,kwargs['timeout'])
            return self.query(args,**kwargs)
        with patch.object(evidence.time,'monotonic',side_effect=lambda:self.time), \
                patch.object(evidence.subprocess,'check_output',side_effect=timed_query):
            live=evidence.motion_observer(UDID,self.app)
            with self.assertRaises(subprocess.TimeoutExpired):
                live.begin(45)
            report=live.failure_diagnostic()
            self.assertEqual(report['error'],'TimeoutExpired')
            self.assertEqual(report['elapsedSeconds'],35)
            self.assertEqual(report['stages'],[dict(stage='get-app-container',startedSeconds=0,
                durationSeconds=35,status='failed',error='TimeoutExpired')])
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
                live.begin(44)
        self.assertFalse(self.receipt.exists())

    def test_missing_duplicate_wrong_pid_or_stale_receipt_is_terminal(self):
        with patch.object(evidence.time,'monotonic',side_effect=lambda:self.time), \
                patch.object(evidence.subprocess,'check_output',side_effect=self.query):
            live=evidence.motion_observer(UDID,self.app)
            with self.assertRaises(ValueError):
                live(44)
            self.assertTrue(live.started)
            with self.assertRaises(ValueError):
                live.begin(44)
            self.assertFalse(self.receipt.exists())
            for wrong_action in (lambda obs:obs.begin(44), lambda obs:obs(45)):
                live=evidence.motion_observer(UDID,self.app)
                live.begin(44)
                count=len(self.calls)
                with self.assertRaises(ValueError):
                    wrong_action(live)
                with self.assertRaises(ValueError):
                    live(44)
                self.assertEqual(len(self.calls),count)
                self.assertFalse(self.receipt.exists())
            self.receipt.write_text("stale launch receipt")
            live=evidence.motion_observer(UDID,self.app)
            count=len(self.calls)
            with self.assertRaises(ValueError):
                live.begin(44)
            self.assertEqual(len(self.calls),count)
            self.assertEqual(self.receipt.read_text(),"stale launch receipt")
            self.receipt.unlink()
            live=evidence.motion_observer(UDID,self.app)
            live.begin(44)
            self.receipt.write_text("late stale receipt")
            with self.assertRaises(FileExistsError):
                live(44)
            self.assertEqual(self.receipt.read_text(),"late stale receipt")
            self.assertEqual(list(self.app.glob(".install-receipt-*")),[])

    def test_real_loopback_handshake_gates_first_callback_and_disables_retry(self):
        from http.client import HTTPConnection
        from http.server import HTTPServer
        import record
        class HaltTour(RuntimeError):
            pass
        welcome=dict(pid=44,elapsedUs=1,rss=1,cacheBytes=0,frameTimingsUs=[],tabs=[])
        for case in ('missing','duplicate','wrong','malformed','authority-timeout','valid'):
            output=self.app/('capture-'+case)
            box={}
            def bind(_address, handler):
                server=HTTPServer(('127.0.0.1',0),handler)
                box['port']=server.server_port
                return server
            def stop(out,device,server,thread,writer,primary):
                server.shutdown()
                server.server_close()
                thread.join(timeout=3)
                self.assertFalse(thread.is_alive())
            def send(route, data):
                connection=HTTPConnection('127.0.0.1',box['port'],timeout=3)
                try:
                    connection.request('POST','/'+route,json.dumps(data),{'Content-Type':'application/json'})
                    reply=connection.getresponse()
                    reply.read()
                    return reply.status
                finally:
                    connection.close()
            def tour(*args,**kwargs):
                pristine=kwargs['pristine']
                self.assertTrue(pristine())
                if case=='malformed':
                    self.assertEqual(send('install-ready',{'pid':False}),500)
                elif case=='missing':
                    self.assertEqual(send('measure/light/welcome',welcome),500)
                elif case=='authority-timeout':
                    self.assertEqual(send('install-ready',{'pid':44}),500)
                else:
                    self.assertEqual(send('install-ready',{'pid':44}),204)
                    self.assertFalse((output/'installed.json').exists())
                    if case=='duplicate':
                        self.assertEqual(send('install-ready',{'pid':44}),500)
                    elif case=='wrong':
                        self.assertEqual(send('measure/light/welcome',dict(welcome,pid=45)),500)
                    else:
                        self.assertEqual(send('measure/light/welcome',welcome),204)
                        receipt=json.loads((output/'installed.json').read_text())
                        self.assertEqual(receipt['livePID'],44)
                self.assertFalse(pristine())  # Includes rejected real callbacks.
                if case!='valid':
                    self.assertFalse((output/'installed.json').exists())
                raise HaltTour('host fixture stops after first callback')
            def query(args,**kwargs):
                if case=='authority-timeout' and args==['xcrun','simctl','get_app_container',UDID,motion.PACKAGE_ID,'app']:
                    self.assertGreater(kwargs['timeout'],0)
                    self.assertLessEqual(kwargs['timeout'],35)
                    raise subprocess.TimeoutExpired(args,kwargs['timeout'])
                return self.query(args,**kwargs)
            with self.subTest(case=case),patch.dict(motion.os.environ,
                    dict(GITHUB_ACTIONS='true',RUNNER_ENVIRONMENT='github-hosted',
                         SOURCE_SHA='test',RECIPE_SHA='test')), \
                    patch.object(motion,'read',side_effect=lambda *a,**k:
                                 '' if 'diff' in a else '0:01' if a[0]=='ps' else 'test'), \
                    patch.object(motion,'ios_launch_admission',return_value=(self.app/'Runner.app','f'*64,'a'*64)),patch.object(record,'create_device',
                        return_value=(UDID,{})),patch.object(motion,'startup',return_value=({},None)), \
                    patch.object(motion.ios_motion_host,'confirm_listapps_support',return_value=Mock()), \
                patch.object(motion.ios_motion_host,'preflight'), \
                    patch.object(motion.ios_motion_host,'capture_timeout') as diagnostic, \
                    patch.object(motion.ios_motion_host,'capture_install_observation') as timing, \
                    patch.object(motion,'AppleReview',return_value=Mock(failure=None)), \
                    patch.object(motion,'HTTPServer',side_effect=bind), \
                    patch.object(motion,'dispose_ios_capture',side_effect=stop), \
                    patch.object(evidence.subprocess,'check_output',side_effect=query), \
                    patch.object(supervisor,'guarded_capture',side_effect=tour), \
                    self.assertRaises(HaltTour):
                motion.capture(self.app,output,'ios',True)
            if case=='authority-timeout':
                diagnostic.assert_called_once()
                self.assertEqual(diagnostic.call_args.args[:3],(output,UDID,'tour'))
                self.assertIsInstance(diagnostic.call_args.args[3],subprocess.TimeoutExpired)
                timing.assert_called_once()
                self.assertEqual(timing.call_args.args[:2],(output,UDID))
                self.assertEqual(timing.call_args.args[2]['stages'][0]['error'],'TimeoutExpired')
                self.assertFalse(timing.call_args.kwargs['include_host'])
            else:
                diagnostic.assert_not_called()
                timing.assert_not_called()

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
