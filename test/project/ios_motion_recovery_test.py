"""Host regressions for a0f0f72 launch/frame failures. No native capture here."""
import json
from pathlib import Path
from queue import Empty
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import Mock, patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/video'))
import motion_review as motion
import window_capture as window
import ios_capture_supervisor as supervisor

UDID='A28350C0-960E-46DD-934E-3E92B7B6C8C1'


class IOSMotionRecovery(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name)
        self.app=self.root/'app'
        self.out=self.root/'out'
        self.out.mkdir()
        (self.app/motion.LAUNCH).parent.mkdir(parents=True)
        (self.app/motion.LAUNCH).write_text('observer fixture')
        self.bundle=self.app/motion.IOS_BUNDLE
        kernel=self.bundle/motion.IOS_KERNEL
        kernel.parent.mkdir(parents=True)
        kernel.write_bytes(b'host fixture')
        self.env=patch.dict(motion.os.environ,dict(SOURCE_SHA='a'*40,RECIPE_SHA='b'*40))
        self.env.start()
        self.addCleanup(self.env.stop)
        self.video=Mock(parts=[],current=None,failure=None)
        self.receipts=Mock()
        self.terminations=[]
        self.first=dict(name='cold',pid=44,rss=300,entryUs=10,afterFirstRasterUs=11,pausedUs=0,resumedUs=0)
        self.second=dict(self.first,name='resume',entryUs=40,afterFirstRasterUs=42,pausedUs=20,resumedUs=30)

    def simctl(self,*cmd,**kwargs):
        if cmd[2]=='get_app_container': return str(self.bundle)
        if cmd[2]=='install': return ''
        if cmd[2]=='terminate':
            self.terminations.append(cmd)
            if len(self.terminations)>1:
                raise subprocess.CalledProcessError(3,cmd)
            return ''
        self.fail('unexpected native command '+repr(cmd))

    def test_screenshot_failure_before_recorded_launch_preserves_original(self):
        failed=subprocess.TimeoutExpired(['xcrun','simctl','io',UDID,'screenshot','chapter-001.png'],12)
        self.video.scene.side_effect=failed
        events=iter([self.first,self.second])
        self.receipts.get.side_effect=lambda **k:(time.monotonic_ns()+1,dict(next(events)))
        with patch.object(motion,'read',side_effect=self.simctl), \
                patch.object(motion,'AppleReview',return_value=self.video), \
                patch.object(motion,'launch_status',side_effect=[
                    'eugggeneee.journal: 44','com.apple.Preferences: 66','eugggeneee.journal: 44',
                    'com.apple.Preferences: 66']), \
                patch.object(motion.time,'sleep'),self.assertRaises(subprocess.TimeoutExpired) as ctx:
            motion.startup(self.app,self.out,'ios',UDID,window.SIZE,self.receipts)
        self.assertIs(ctx.exception,failed)
        self.assertEqual(len(self.terminations),1)
        self.assertEqual(json.loads((self.out/'launch/lifecycle.json').read_text())['recorded'],{})
        self.assertFalse((self.out/'launch/recorded-cleanup-errors.json').exists())

    def test_known_launch_cleanup_failure_never_replaces_primary(self):
        self.receipts.get.side_effect=Empty
        def fail_termination(*cmd,**kwargs):
            if cmd[2]=='terminate':
                self.terminations.append(cmd)
                raise subprocess.CalledProcessError(3,cmd)
            return self.simctl(*cmd,**kwargs)
        with patch.object(motion,'read',side_effect=fail_termination), \
                patch.object(motion,'launch_status',return_value='eugggeneee.journal: 44'), \
                patch.object(motion,'AppleReview',return_value=self.video), \
                self.assertRaisesRegex(TimeoutError,'measured cold'):
            motion.startup(self.app,self.out,'ios',UDID,window.SIZE,self.receipts)
        self.assertEqual(len(self.terminations),1)
        report=json.loads((self.out/'launch/measured-cleanup-errors.json').read_text())
        self.assertEqual(report[0]['step'],'terminate')
        self.assertIn('CalledProcessError(3',report[0]['error'])

    def test_termination_error_without_primary_is_still_terminal(self):
        failed=subprocess.CalledProcessError(3,['simctl','terminate'])
        with patch.object(motion,'read',side_effect=failed), \
                self.assertRaises(subprocess.CalledProcessError) as ctx:
            motion.finish_ios_launch_stage(['xcrun','simctl'],UDID,'recorded',
                self.out,{},self.video,Mock(),44,None)
        self.assertIs(ctx.exception,failed)
        self.assertTrue((self.out/'recorded-cleanup-errors.json').is_file())

    def test_screenshot_file_after_timed_out_native_command_is_not_evidence(self):
        saved=self.root/'Xcode/Applications/Simulator.app'
        saved.mkdir(parents=True)
        recorder=window.AppleReview({'cold'},self.out,'ios',UDID,window.SIZE)
        def native(*args,**kwargs):
            if args[0]=='xcode-select': return str(saved.parent.parent)
            if args[4]=='screenshot':
                Path(args[-1]).write_bytes(b'partial screenshot from blocked command')
                raise subprocess.TimeoutExpired(args,12)
            self.fail('unexpected native command '+repr(args))
        with patch.object(recorder,'check_device'),patch.object(window,'capture_tool',return_value=self.root/'tool'), \
                patch.object(window,'read',side_effect=native),self.assertRaises(subprocess.TimeoutExpired):
            recorder.scene('cold')
        self.assertTrue((self.out/'chapter-001.png').exists())
        self.assertEqual(recorder.current['captureStage'],'reference-screenshot')
        self.assertIn('TimeoutExpired',recorder.failure)
        self.assertFalse(recorder.parts)
        self.assertFalse(recorder.seen)

    def test_blocking_native_step_is_bounded_even_when_test_process_would_keep_running(self):
        command=[sys.executable,'-u','-c',
                 'import time;print("JOURNAL_MOTION_STEP_BEGIN measure/dark/settings/pump");time.sleep(20)']
        log=self.out/'tour.log'
        before=time.monotonic()
        with self.assertRaisesRegex(TimeoutError,'measure/dark/settings/pump'):
            supervisor.run_capture(command,self.app,log,launch_timeout=None,total_timeout=5,motion_step_timeout=.15)
        self.assertLess(time.monotonic()-before,5)
        self.assertIn('JOURNAL_MOTION_STEP_BEGIN measure/dark/settings/pump',log.read_text())

    def test_real_completed_step_with_same_marker_pair_does_not_inhibit_normal_exit(self):
        command=[sys.executable,'-u','-c',
                 'print("JOURNAL_MOTION_STEP_BEGIN measure/dark/settings/pump");'
                 'print("JOURNAL_MOTION_STEP_END measure/dark/settings/pump")']
        supervisor.run_capture(command,self.app,self.out/'tour.log',launch_timeout=None,
                               total_timeout=5,motion_step_timeout=1)

    def test_missing_end_or_mismatched_marker_cannot_be_a_success(self):
        for end in ('','print("JOURNAL_MOTION_STEP_END measure/dark/settings/other")'):
            command=[sys.executable,'-u','-c',
                     'print("JOURNAL_MOTION_STEP_BEGIN measure/dark/settings/pump");'+end]
            with self.subTest(end=end),self.assertRaisesRegex(RuntimeError,'Native motion step'):
                supervisor.run_capture(command,self.app,self.out/'tour.log',launch_timeout=None,
                                       total_timeout=5,motion_step_timeout=1)

    def test_no_retry_after_native_step_timeout(self):
        failure=supervisor.MotionStepTimeout('measure/dark/settings/pump')
        with patch.object(supervisor,'reviewed_sdk',return_value=True), \
                patch.object(supervisor,'project_ready',return_value=True), \
                patch.object(supervisor,'prewarm') as warm, \
                patch.object(supervisor,'run_capture',side_effect=failure) as run, \
                self.assertRaises(supervisor.MotionStepTimeout):
            supervisor.guarded_capture(['flutter','test'],self.app,self.out/'tour.log',UDID,
                pristine=lambda:True,motion_step_timeout=120)
        warm.assert_called_once()
        run.assert_called_once()
        self.assertEqual(run.call_args.kwargs['motion_step_timeout'],120)


if __name__=='__main__': unittest.main()
