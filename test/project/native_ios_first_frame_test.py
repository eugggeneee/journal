"""Exercise the normal iOS native recorder timing handshake, not synthetic video."""
import copy
import hashlib
import inspect
import json
import os
from pathlib import Path
import signal
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'scripts/video'))
import native


# A deterministic local process simulates only the documented simctl stderr
# handshake and controlled termination. It never writes pixels or an MP4.
RECORDER = r'''import signal,sys,time
signal.signal(signal.SIGINT, lambda *_: sys.exit(0))
sys.stderr.write('Recording request accepted\n')
sys.stderr.write('native log noise\n' * 32768)
sys.stderr.flush()
mode = sys.argv[1]
if mode == 'exit': sys.exit(1)
if mode == 'ready':
    time.sleep(1.9)
    sys.stderr.write('Recording started\n'); sys.stderr.flush()
while True: time.sleep(.025)
'''


class FirstFrameTest(unittest.TestCase):
    @staticmethod
    def launch_fixture(mode, processes):
        popen = subprocess.Popen
        def start(command, **kwargs):
            assert command[:4] == ['xcrun','simctl','io','unit-device']
            assert command[4] == 'recordVideo'
            assert kwargs['stderr'] is not subprocess.PIPE
            assert stat.S_ISREG(os.fstat(kwargs['stderr'].fileno()).st_mode)
            process = popen([sys.executable,'-u','-c',RECORDER,mode], **kwargs)
            processes.append(process)
            return process
        return start

    def test_normal_capture_waits_for_observed_ios_frame_only(self):
        # The production original tour used to omit wait_ios even though this
        # helper already existed; keep the exact call wired at the entry point.
        source = inspect.getsource(native.capture)
        self.assertIn("writer=Chapters(expected,out,platform,device,size,wait_ios=platform=='ios')",source)

    def test_real_stderr_notice_anchors_wall_offsets_and_excludes_startup_delay(self):
        with tempfile.TemporaryDirectory() as folder:
            processes=[]
            writer=native.Chapters({'light/home','light/schedule'},Path(folder),'ios','unit-device',
                                   (1206,2622),wait_ios=True)
            try:
                with patch.object(native.subprocess,'Popen',side_effect=self.launch_fixture('ready',processes)):
                    writer.start()
                first=writer.current
                self.assertEqual(first['firstFrame'],'simctl: Recording started')
                startup=first['started']-first['requested']
                self.assertGreaterEqual(startup,1.8)
                self.assertIsNone(processes[0].poll())
                clock_before = time.monotonic()-writer.wall_zero-first['started']
                writer.mark('light/home'); writer.seen.add('light/home')
                clock_after = time.monotonic()-writer.wall_zero-first['started']
                time.sleep(.04)
                writer.mark('light/schedule'); writer.seen.add('light/schedule')
                writer.stop()
                self.assertIsNone(writer.process)
                self.assertIsNotNone(processes[0].poll())
                part=writer.parts[0]
                duration=part['ended']-part['started']
                self.assertGreater(duration,0)
                self.assertGreaterEqual(part['scenes'][0]['wallOffsetSeconds'],clock_before-.001)
                self.assertLessEqual(part['scenes'][0]['wallOffsetSeconds'],clock_after+.001)
                self.assertAlmostEqual(part['ended']-part['requested']-duration,startup,places=6)
                self.assertGreaterEqual(part['scenes'][1]['wallOffsetSeconds'],part['scenes'][0]['wallOffsetSeconds'])
                # Old Popen wall origin would have put the callback outside
                # the same strict duration+1.5 window. No tolerance changed.
                synthetic_media_bound = part['scenes'][-1]['wallOffsetSeconds']+.01
                self.assertGreater(part['scenes'][-1]['wallOffsetSeconds']+startup,synthetic_media_bound+1.5)
                with patch.object(native,'probe',return_value={'durationSeconds':duration}):
                    self.assertIs(writer.finish()[0],part)
                part['scenes'][-1]['wallOffsetSeconds']=duration+1.501
                with patch.object(native,'probe',return_value={'durationSeconds':duration}), \
                     self.assertRaisesRegex(ValueError,'Scene timestamp not inside native chapter chapter-001.mp4'):
                    writer.finish()
            finally:
                writer.abort()
                for process in processes:
                    if process.poll() is None:
                        process.kill(); process.wait(timeout=5)

    def test_missing_notice_and_early_exit_reap_child_and_never_admit_a_chapter(self):
        wait = native.wait_for_first_frame
        for mode, error in (('silent',TimeoutError),('exit',ValueError)):
            with self.subTest(mode=mode), tempfile.TemporaryDirectory() as folder:
                processes=[]
                writer=native.Chapters({'light/home'},Path(folder),'ios','unit-device',
                                       (1206,2622),wait_ios=True)
                try:
                    with patch.object(native.subprocess,'Popen',side_effect=self.launch_fixture(mode,processes)), \
                         patch.object(native,'wait_for_first_frame',side_effect=lambda p,log:wait(p,log,timeout=.4 if mode=='silent' else 3)), \
                         self.assertRaises(error):
                        writer.start()
                    self.assertEqual(len(processes),1)
                    self.assertIsNotNone(processes[0].poll())
                    self.assertIsNone(writer.process)
                    self.assertIsNone(writer.current)
                    self.assertEqual(writer.parts,[])
                    self.assertEqual(writer.seen,set())
                    with self.assertRaises(ValueError): writer.finish()
                finally:
                    writer.abort()
                    for process in processes:
                        if process.poll() is None:
                            process.kill(); process.wait(timeout=5)

    def test_existing_manifest_accepts_witnessed_ios_origin_but_not_timing_drift(self):
        import video_manifest as manifest
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            identity={'schema':'journal-native-video-v1','sha':'a'*40,'recipe':'b'*40,
                      'tag':'v1.1.1-beta.28','platform':'ios','profile':'phone-portrait',
                      'theme':'light','channel':'beta','release_id':1,'runner':'macos-15','assets':{
                          'Journal-v1.1.1-beta.28-android.apk':'sha256:'+'1'*64,
                          'Journal-v1.1.1-beta.28-ios.ipa':'sha256:'+'2'*64}}
            key=hashlib.sha256(json.dumps(identity,sort_keys=True).encode()).hexdigest()
            identity['key']=key
            path=root/'chapter-001.mp4';path.write_bytes(b'unit test only, not a native video')
            installed=root/'installed.json';installed.write_text(json.dumps({
                'tag':identity['tag'],'sourceSHA':identity['sha'],'recipeSHA':identity['recipe'],
                'model':'iPhone 17','bundleID':'eugggeneee.journal','fixtureSHA256':'c'*64,
                'sourceLockSHA256':'d'*64,'runtime':'com.apple.CoreSimulator.SimRuntime.iOS-26-2',
                'installedSHA256':{'Runner':'1'*64,'Info.plist':'2'*64,'App.framework/App':'3'*64}}))
            proof={'identity':identity,'run':'1','attempt':'1','startedUtc':'2027-01-01T00:00:00+00:00',
                   'finishedUtc':'2027-01-01T00:01:00+00:00','sceneCount':1,'expectedScenes':['light/home'],
                   'installedSHA256':manifest.sha(installed),'fixtureSHA256':'e'*64,'baseFixtureSHA256':'c'*64,
                   'lockSHA256':'d'*64,'sourceLockSHA256':'d'*64,
                   'device':{'profile':'phone-portrait','model':'iPhone 17','orientation':'portrait',
                             'nativeFramebuffer':[1206,2622],'videoFramebuffer':[1206,2622],
                             'environment':'iOS Simulator','os':'26.2'},
                   'chapters':[{'file':path.name,'requested':1.,'started':4.5,'ended':6.5,
                                'firstFrame':'simctl: Recording started','durationSeconds':2.,
                                'width':1206,'height':2622,'encodedWidth':1206,'encodedHeight':2622,
                                'rotationDegrees':0,'frames':60,'measuredFps':30.,'maxInterframeSeconds':.1,
                                'sha256':manifest.sha(path),'bytes':path.stat().st_size,
                                'scenes':[{'id':'light/home','wallOffsetSeconds':.2}]}]}
            output=root/'manifest.json';output.write_text(json.dumps(proof))
            self.assertEqual(manifest.verify(root,key)['chapters'][0]['firstFrame'],'simctl: Recording started')
            for field,value in (('ended',9.501),('durationSeconds',10.),('maxInterframeSeconds',2.001)):
                broken=copy.deepcopy(proof);broken['chapters'][0][field]=value
                output.write_text(json.dumps(broken))
                with self.subTest(field=field),self.assertRaises(ValueError):
                    manifest.verify(root,key)
            broken=copy.deepcopy(proof);broken['chapters'][0]['scenes'][0]['wallOffsetSeconds']=3.501
            output.write_text(json.dumps(broken))
            with self.assertRaises(ValueError): manifest.verify(root,key)

    def test_original_strict_decoded_timeline_is_not_relaxed(self):
        self.assertEqual(native.check_timeline([0.,2.],2.1),2.)
        for frames,duration in (([0.,2.001],2.1),([0.,0.],1.),([0.,.1],2.101),
                                ([2.001,2.1],2.2),([0.,float('nan')],1.)):
            with self.subTest(frames=frames,duration=duration),self.assertRaises(ValueError):
                native.check_timeline(frames,duration)


if __name__ == '__main__': unittest.main()
