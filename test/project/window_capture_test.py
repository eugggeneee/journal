"""Host-only adversarial inputs. No sample here is a native capture."""
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'scripts/video'))
import window_capture as window

UDID = 'A1F5DF00-3ABB-40D5-A01F-ADC949044053'


class WindowCaptureTest(unittest.TestCase):
    def test_target_is_exact_and_exclusive(self):
        d = dict(state='Booted',udid=UDID,deviceTypeIdentifier=window.TARGET,name='Journal pack')
        window.require_device({window.RUNTIME:[d,{'state':'Shutdown'}]},UDID)
        for data in ({}, {'other':[d]}, {window.RUNTIME:[d,d]},
                     {window.RUNTIME:[d|dict(deviceTypeIdentifier='iPad')]},
                     {window.RUNTIME:[d|dict(name='Journal pack 2')]},
                     {window.RUNTIME:[d|dict(udid='DEAD')]}):
            with self.subTest(data=data), self.assertRaises(ValueError):
                window.require_device(data,UDID)

    def test_window_permission_and_no_upscaling(self):
        ready = dict(window=4, origin=[4,40], windowSize=[1220,2690], title='Journal pack',
                     device=UDID,codec='hevc',preflight=True)
        window.geometry(ready,UDID,'hevc')
        for bad in [dict(preflight=False),dict(device=''),dict(codec='h264'),dict(window=0),
                    dict(windowSize=[1024,2400]),dict(origin=[4,72]),dict(origin=[.1,0]),
                    dict(title='Journal pack backup')]:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                window.geometry(ready|bad,UDID,'hevc')

    def test_exact_complete_samples_have_to_survive_encoding(self):
        def decoded(ticks):
            return [dict(pts=x,best_effort_timestamp=x) for x in ticks]
        ready = dict(first=4000,scale=600)
        times = [4000,4010,4020,4021]
        frames = decoded([0,10,20,21])
        window.verify_ticks(ready,ready|dict(ticks=times),frames,'1/600')
        # A duplicated source pair must fail even if decoding invents a DTS.
        for ticks in ([4000,4010,4010,4021], [4000,4010,4005,4021], [4000,4010,4020,5221],
                      [4001,4010,4020,4021],times[:2]):
            with self.assertRaises(ValueError):
                window.verify_ticks(ready,ready|dict(ticks=ticks),decoded([t-4000 for t in ticks]),'1/600')
        for corrupt in (frames[1:],frames+[frames[-1]],decoded([0,10,19,21]),
                        frames[:-1]+[dict(pts=21,best_effort_timestamp=-1)]):
            with self.assertRaises(ValueError):
                window.verify_ticks(ready,ready|dict(ticks=times),corrupt,'1/600')
        with self.assertRaises(ValueError):
            window.verify_ticks(ready,ready|dict(ticks=times),frames,'1/1000')

    def test_old_original_pts_defect_reproduces_even_if_decoder_is_monotone(self):
        ready = dict(first=0,scale=600)
        with self.assertRaises(ValueError):
            window.verify_ticks(ready, ready|dict(ticks=[0,471,471,501]),
                [dict(pts=x,best_effort_timestamp=x) for x in (0,471,472,501)],'1/600')

    def test_error_never_yields_a_finished_part(self):
        with TemporaryDirectory() as directory:
            for returncode in (0,1):
                recorder = window.AppleReview({'cold'},Path(directory),'ios',UDID,window.SIZE)
                p = recorder.process = Mock()
                p.poll.return_value = None
                p.returncode = returncode
                recorder.current = {'file':'chapter-001.mp4'}
                with self.assertRaises(ValueError):
                    recorder.stop()
                self.assertFalse(recorder.parts)

    def test_serial_apple_jobs_and_isolated_window_only(self):
        code = (ROOT/'scripts/video/SimulatorWindow.swift').read_text()
        self.assertLess(code.index('@MainActor static func main()'), code.index('NSApplication.shared'))
        self.assertLess(code.index('NSApplication.shared'), code.index('CGPreflightScreenCaptureAccess()'))
        for required in ['CGPreflightScreenCaptureAccess()', 'AXIsProcessTrusted()',
                         'SCContentFilter(desktopIndependentWindow:window)', 'status == .complete',
                         'config.capturesAudio = false','withPresentationTime:pts',
                         'config.scalesToFit = false']:
            self.assertIn(required,code)
        for forbidden in ('CGRequestScreenCaptureAccess', 'SCContentFilter(display:', 'tccutil'):
            self.assertNotIn(forbidden,code)
        widget = (ROOT/'.github/workflows/widget-probes.yml').read_text().split('\n  android:')[0]
        for required in ('max-parallel: 1','device: [iPhone, iPad]','runs-on: xcode-27'):
            self.assertIn(required, widget)
        motion = (ROOT/'.github/workflows/motion-review.yml').read_text()
        self.assertIn('SimulatorWindow.swift -o',motion)
        self.assertIn("matrix.platform == 'ios' && 'serial' || matrix.side", motion)

    def test_standard_apple_runners_share_queue_without_displacing_pending_jobs(self):
        workflows = ROOT/'.github/workflows'
        widget = (workflows/'widget-probes.yml').read_text().split('  apple:',1)[1].split('  android:',1)[0]
        motion = (workflows/'motion-review.yml').read_text()
        group = 'group: journal-native-${{ github.event.pull_request.head.sha || github.sha }}-'
        self.assertIn(group+'serial', widget)
        self.assertIn(group+"${{ matrix.platform == 'ios' && 'serial' || matrix.side }}",motion)
        for job in (widget,motion):
            self.assertIn('queue: max',job)
            self.assertNotIn('cancel-in-progress: true',job)
            self.assertNotIn('-large',job)
            self.assertNotIn('-xlarge',job)
        self.assertIn("matrix.platform == 'ios' && 'macos-26-intel' || 'ubuntu-latest'",motion)
        self.assertIn('Build version 17C529',motion)
        self.assertIn('-target x86_64-apple-macosx15.0',motion)
        self.assertIn('test "$(uname -m)" = x86_64',motion)
        self.assertNotIn('--no-dds', motion)
        self.assertIn('iphonesimulator --show-sdk-version',motion)
