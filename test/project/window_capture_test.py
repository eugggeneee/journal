"""Host-only adversarial inputs. No sample here is a native capture."""
from pathlib import Path
import os
import subprocess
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

    def test_actual_candidate_small_window_cannot_be_native_evidence(self):
        ready = dict(window=1, origin=[0,0], windowSize=[440,939], title='Journal pack',
                     device=UDID,codec='h264',preflight=True)
        with self.assertRaises(ValueError):
            window.geometry(ready,UDID,'h264')
        # Native-sized geometry is still only one condition; the actual
        # independent reference and source PTS checks remain separate.
        window.geometry(ready|dict(windowSize=list(window.SIZE)),UDID,'h264')

    def test_resize_readiness_is_bounded_and_keeps_native_viewport_gate(self):
        code = (ROOT/'scripts/video/SimulatorWindow.swift').read_text()
        readiness = code.split('private func readyWindow',1)[1].split('// Find a 1:1 integer crop',1)[0]
        self.assertEqual(readiness.count('try pixelAccurate(owner)'),1)
        self.assertIn('let deadline = clock.now.advanced(by:.seconds(6))',readiness)
        self.assertIn('while clock.now < deadline',readiness)
        self.assertEqual(readiness.count('try check(clock.now < deadline'),3)
        self.assertIn('window.owningApplication?.processID == owner',readiness)
        self.assertIn('try check(nativeViewport(size)',readiness)
        # A previously native viewport takes the immediate path; only a
        # measured short dimension enters the single-action deadline branch.
        guard = ('if filter.contentRect.width*CGFloat(filter.pointPixelScale) < CGFloat(width) ||\n'
                 '       filter.contentRect.height*CGFloat(filter.pointPixelScale) < CGFloat(height) {')
        self.assertIn(guard,readiness)
        self.assertLess(readiness.index('"Initial Simulator"'),readiness.index(guard))
        self.assertLess(readiness.index(guard),readiness.index('let deadline'))
        self.assertLess(readiness.index('let deadline'),readiness.index('try pixelAccurate(owner)'))
        self.assertLess(readiness.index('"After Pixel Accurate"'),readiness.index('if nativeViewport(size) { break }'))
        self.assertEqual(readiness.count('Pixel Accurate geometry readiness timed out at \\(size.w)x\\(size.h)'),3)
        self.assertIn('No full-resolution viewport in \\(size.w)x\\(size.h)',readiness)
        self.assertIn('(width...width+350).contains(size.w) && (height...height+550).contains(size.h)',code)
        self.assertIn('screen.convertRectToBacking(screen.frame).size',code)
        self.assertIn('pointPixelScale=\\(scale)',code)
        self.assertIn('config.ignoreGlobalClipSingleWindow = true',code)
        self.assertIn('config.scalesToFit = false',code)
        self.assertIn('deadline = time.monotonic()+20',Path(window.__file__).read_text())
        for forbidden in ('CGDisplaySetDisplayMode', 'CGRequestScreenCaptureAccess', 'tccutil'):
            self.assertNotIn(forbidden,code)

    def test_rejected_sample_is_diagnostic_and_does_not_change_one_to_one_gate(self):
        code=(ROOT/'scripts/video/SimulatorWindow.swift').read_text()
        match=code.split('private func locate',1)[1].split('private final class Receiver',1)[0]
        self.assertIn('try check(best < probes.count*3*6 && best < second',match)
        self.assertIn('bandMeanAbsRGB',match)
        self.assertIn('probedAlphaMin',match)
        source=code.split('func rejectedSample',1)[1].split('func append(',1)[0]
        for exact in ('data.append(pixels.advanced(by:row*stride),count:w*4)',
                      'SHA256.hash(data:bytes)','"sourcePTS":pts.value',
                      '"sourceTimeScale":pts.timescale','"originalRowBytes":stride',
                      'CVImageBufferGetColorSpace','prefix+".rejected.bgra"'):
            self.assertIn(exact,source)
        self.assertIn('if !mismatch.isEmpty {',code)
        self.assertLess(code.index('crop = try locate('),code.index('try rejectedSample(source'))
        self.assertLess(code.index('try rejectedSample(source'),code.index('writer.startSession(atSourceTime:pts)'))
        self.assertIn('SCContentFilter(desktopIndependentWindow:window)',code)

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

    def test_exited_actual_recorder_retains_native_rejection_diagnostics_not_success(self):
        with TemporaryDirectory() as directory:
            recorder=window.AppleReview({'cold','resume'},Path(directory),'ios',UDID,window.SIZE)
            recorder.current={'file':'chapter-001.mp4','scenes':[{'id':'cold'}],'started':0}
            recorder.seen={'cold'}
            log=Path(directory)/'chapter-001.log'
            with log.open('wb') as trace:
                process=subprocess.Popen(
                    [sys.executable,'-c','import sys;print("Rejected original sample: actual writer error");sys.exit(1)'],
                    stdout=trace,stderr=subprocess.STDOUT)
                self.assertEqual(process.wait(timeout=5),1)
            recorder.process=process
            with self.assertRaisesRegex(ValueError,'Native recorder exited during scene'):
                recorder.scene('resume')
            self.assertIn('actual writer error',recorder.failure)
            self.assertFalse(recorder.parts)
            self.assertEqual(recorder.seen,{'cold'})
            self.assertFalse((Path(directory)/'chapter-001.mp4.pts.json').exists())

    def test_writer_rejection_receipt_is_diagnostic_only_and_retains_original_ticks(self):
        code=(ROOT/'scripts/video/SimulatorWindow.swift').read_text()
        detail=code.split('func saveWriterRejection',1)[1].split('func append(',1)[0]
        for required in ('"diagnosticOnly":true','"acceptedSourceTicks":ticks','"rejectedSourcePTS":pts.value',
                         '"rejectedTimeScale":pts.timescale','writer.status.rawValue','writer.error',
                         'NSUnderlyingErrorKey','prefix+".writer-rejected.json"'):
            self.assertIn(required,detail)
        self.assertIn('if !adaptor.append(destination,withPresentationTime:pts)',code)
        self.assertLess(code.index('saveWriterRejection(pts,source,destination)'),code.index('ticks.append(pts.value)'))
        self.assertIn('fail("Rejected original sample")',code)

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
        native = (ROOT/'.github/workflows/native-app.yml').read_text().split('\n  android:')[0]
        for required in ('max-parallel: 1','device: iPhone, runner: xcode-27','device: iPad, runner: macos-15','runs-on: ${{ matrix.runner }}'):
            self.assertIn(required, native)
        motion = (ROOT/'.github/workflows/motion-review.yml').read_text()
        self.assertIn('SimulatorWindow.swift -o',motion)
        self.assertIn("matrix.platform == 'ios' && 'serial' || matrix.side", motion)

    def test_standard_apple_runners_share_queue_without_displacing_pending_jobs(self):
        workflows = ROOT/'.github/workflows'
        native = (workflows/'native-app.yml').read_text().split('  apple:',1)[1].split('  android:',1)[0]
        motion = (workflows/'motion-review.yml').read_text()
        group = 'group: journal-native-${{ github.event.pull_request.head.sha || github.sha }}-'
        self.assertIn(group+'serial', native)
        self.assertIn(group+"${{ matrix.platform == 'ios' && 'serial' || matrix.side }}",motion)
        for job in (native,motion):
            self.assertIn('queue: max',job)
            self.assertNotIn('cancel-in-progress: true',job)
            self.assertNotIn('-large',job)
            self.assertNotIn('-xlarge',job)
        # Both sides use the same standard Tahoe Intel experiment;
        # don't mix Intel/ARM measurements or change the native SDK gate.
        self.assertIn("matrix.platform == 'ios' && 'macos-26-intel' || 'ubuntu-24.04'",motion)
        self.assertIn('Build version 17C529',motion)
        self.assertIn('-target x86_64-apple-macosx15.0',motion)
        self.assertEqual(motion.count('test "$(uname -m)" = x86_64'),2)
        self.assertEqual(motion.count('test "${RUNNER_ARCH:-}" = X64'),2)
        self.assertEqual(motion.count('[[ "$(sw_vers -productVersion)" == 26.* ]]'),2)
        self.assertNotIn('macos-15-intel',motion)
        self.assertNotIn('--no-dds', motion)
        self.assertIn('iphonesimulator --show-sdk-version',motion)

    def test_tahoe_guard_rejects_other_actual_host_arch_sdk_or_xcode(self):
        # Execute the actual workflow validation shell on controlled CLI
        # fixtures; this proves guard behavior, not a native hosted run.
        motion=(ROOT/'.github/workflows/motion-review.yml').read_text()
        block=motion.split('bash scripts/icons/select_xcode.sh\n',1)[1].split('test -d "$(xcode-select -p)/Applications/Simulator.app"',1)[0]
        guard='set -euo pipefail\n'+block
        with TemporaryDirectory() as temp:
            tools=Path(temp)
            for name,body in {
                    'uname':'printf "%s\\n" "$FIXTURE_UNAME"',
                    'sw_vers':'printf "%s\\n" "$FIXTURE_OS"',
                    'xcodebuild':'printf "%s\\n%s\\n" "$FIXTURE_XCODE" "$FIXTURE_BUILD"',
                    'xcrun':'printf "%s\\n" "$FIXTURE_SDK"'}.items():
                file=tools/name
                file.write_text('#!/bin/sh\n'+body+'\n')
                file.chmod(0o700)
            valid=dict(os.environ,PATH=str(tools)+os.pathsep+os.environ['PATH'],
                       RUNNER_ARCH='X64',FIXTURE_UNAME='x86_64',FIXTURE_OS='26.7.3',
                       FIXTURE_XCODE='Xcode 26.3',FIXTURE_BUILD='Build version 17C529',FIXTURE_SDK='26.2')
            for overrides in ({},{'RUNNER_ARCH':'ARM64'},{'FIXTURE_UNAME':'arm64'},
                              {'FIXTURE_OS':'15.8.3'},{'FIXTURE_XCODE':'Xcode 26.2'},
                              {'FIXTURE_BUILD':'Build version 17C52'},{'FIXTURE_SDK':'26.4'}):
                with self.subTest(overrides=overrides):
                    result=subprocess.run(['bash','-c',guard],env=valid|overrides,timeout=5)
                    self.assertEqual(result.returncode==0,not overrides)
