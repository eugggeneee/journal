"""Exercise the recorder handshake with real subprocesses, not native evidence."""
from contextlib import redirect_stdout
import io
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/video'))
import video_orientation as o


class CalibrationTransport(unittest.TestCase):
    def run_child(self, mode):
        # Only the test child is substituted for simctl. The production
        # first-frame reader, signalling, clock, bounded wait and cleanup are
        # real. This fixture creates no native movie or public proof.
        code = '''import signal, sys, time
from pathlib import Path
p = Path(sys.argv[1])
mode = sys.argv[2]
def received(*_):
    with p.open('a') as f: f.write('stop\\n')
    if mode != 'stuck': sys.exit(0)
signal.signal(signal.SIGINT,received)
if mode == 'exit':
    print('native recorder exit diagnostic',file=sys.stderr,flush=True)
    sys.exit(3)
if mode == 'slow': time.sleep(.15)
if mode != 'no-frame':
    p.write_text('first\\n')
    print('Recording started',file=sys.stderr,flush=True)
else:
    print('native recorder initializing',file=sys.stderr,flush=True)
while True: time.sleep(.025)
'''
        with tempfile.TemporaryDirectory() as work:
            path = Path(work)/'calibration.mp4'
            events = Path(work)/'events.log'
            children=[]
            real_popen=subprocess.Popen
            def launch(command, **kwargs):
                self.assertEqual(command,['xcrun','simctl','io','test-udid','recordVideo','--codec=h264',str(path)])
                self.assertEqual(kwargs['stdout'],subprocess.DEVNULL)
                self.assertNotEqual(kwargs['stderr'],subprocess.DEVNULL)
                child=real_popen([sys.executable,'-u','-c',code,str(events),mode],**kwargs)
                children.append(child)
                return child
            log=io.StringIO()
            with patch.object(o.subprocess,'Popen',side_effect=launch), \
                 patch.object(o,'CALIBRATION_FIRST_FRAME_SECONDS',.5), \
                 patch.object(o,'CALIBRATION_SAMPLE_SECONDS',.025), \
                 patch.object(o,'CALIBRATION_FINALIZE_SECONDS',.3), redirect_stdout(log):
                if mode=='no-frame':
                    with self.assertRaisesRegex(TimeoutError,'first frame'):
                        o.record_calibration('test-udid',path)
                elif mode=='stuck':
                    with self.assertRaises(subprocess.TimeoutExpired):
                        o.record_calibration('test-udid',path)
                elif mode=='exit':
                    with self.assertRaisesRegex(ValueError,'exited before first frame'):
                        o.record_calibration('test-udid',path)
                else:
                    o.record_calibration('test-udid',path)
            self.assertEqual(len(children),1)
            self.assertIsNotNone(children[0].poll(),'Owned calibration child leaked')
            self.assertFalse(path.exists(),'Transport unit test must never fabricate a movie')
            return (events.read_text() if events.exists() else ''),log.getvalue()

    def test_slow_first_frame_precedes_sample_and_sigint(self):
        events,log=self.run_child('slow')
        self.assertEqual(events,'first\nstop\n')
        self.assertIn('first frame enqueued',log)

    def test_no_first_frame_fails_and_reaps_with_actual_log(self):
        events,log=self.run_child('no-frame')
        self.assertEqual(events,'')
        self.assertIn('(first frame) failed',log)
        self.assertIn('native recorder initializing',log)

    def test_finalize_timeout_fails_and_reaps_with_actual_log(self):
        events,log=self.run_child('stuck')
        self.assertEqual(events,'first\nstop\n')
        self.assertIn('(finalize) failed',log)
        self.assertIn('Recording started',log)

    def test_native_early_exit_is_not_certified(self):
        events,log=self.run_child('exit')
        self.assertEqual(events,'')
        self.assertIn('native recorder exit diagnostic',log)


if __name__=='__main__': unittest.main()
