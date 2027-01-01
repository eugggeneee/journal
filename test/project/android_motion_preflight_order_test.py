"""Replay early Android service failure; host fakes are never native proof."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/video'))
sys.path.insert(0,str(ROOT/'scripts/acceptance'))
import motion_review as review
import android_ready as ready

DEVICE='emulator-5554'
AVD='Journal_Pixel10_AppScreens'
ADB=('adb','-s',DEVICE)


class AndroidMotionPreflightOrderTest(unittest.TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root=Path(temp.name)
        config=root/(AVD+'.avd')/'config.ini'
        config.parent.mkdir()
        config.write_text('hw.device.name=pixel_10\nhw.device.manufacturer=Google\n')
        self.env=patch.dict(os.environ,ANDROID_USER_HOME=str(root),ANDROID_AVD_HOME=str(root))
        self.env.start()
        self.addCleanup(self.env.stop)
        home=root/'home';home.mkdir()
        self.home=patch.object(Path,'home',return_value=home)
        self.home.start()
        self.addCleanup(self.home.stop)
        self.out=root/'evidence';self.out.mkdir()
        self.commands=[]
        self.admitted=False
        self.failure=False
        # The exact image gate is exercised separately with SDK metadata and
        # live-response fixtures. Keep this test focused on existing ordering.
        image = patch.object(review.android_motion_image, 'admit', return_value={})
        self.image = image.start()
        self.addCleanup(image.stop)

    def fake_read(self,*cmd,timeout=30,**kwargs):
        self.commands.append(cmd)
        if cmd==('adb','devices'):
            return f'List of devices attached\n{DEVICE}\tdevice'
        self.assertEqual(cmd[:3],ADB)
        if cmd[3:]==('shell','getprop','ro.boot.qemu.avd_name'):
            return AVD
        if cmd[3:]==('emu','avd','name'):
            return AVD+'\nOK'
        # All commands depending on WindowManager or mutating settings
        # must wait for the real launcher readiness gate.
        self.assertTrue(self.admitted,f'premature SDK call: {cmd}')
        args=cmd[4:]
        if args==('getprop','ro.build.fingerprint'):
            return 'google/pixel/test:16'
        if args==('getprop','ro.build.version.sdk'):
            return '36'
        if args==('wm','size'):
            return 'Physical size: 1080x2424'
        if args==('wm','density','400') and self.failure:
            raise subprocess.CalledProcessError(224,cmd)
        if args==('wm','density'):
            return 'Physical density: 420\nOverride density: 400'
        if args[:3]==('settings','get','global'):
            return '1.0'
        return ''

    def observe(self,device):
        self.assertEqual(device,DEVICE)
        self.commands.append(('readiness',device))
        self.admitted=True

    def test_real_preconfiguration_gate_precedes_wm_and_settings(self):
        with patch.object(review,'read',side_effect=self.fake_read), \
                patch.object(review,'android_ready',side_effect=self.observe) as gate, \
                patch.object(review,'diagnostics') as diagnostics:
            device,metadata=review.emulator(self.out)
            self.assertEqual(device,DEVICE)
            self.assertEqual(metadata['displaySize']['effectiveDensityDpi'],400)
            gate.assert_called_once_with(DEVICE)
            gate_index=self.commands.index(('readiness',DEVICE))
            first_wm=min(i for i,c in enumerate(self.commands) if 'wm' in c)
            first_settings=min(i for i,c in enumerate(self.commands) if 'settings' in c)
            self.assertLess(gate_index,first_wm)
            self.assertLess(gate_index,first_settings)
            diagnostics.assert_not_called()
            self.image.assert_called_once()
        source=(ROOT/'scripts/video/motion_review.py').read_text()
        capture=source.split('def capture(',1)[1]
        self.assertLess(capture.index('emulator(out)'),capture.index('android_ready(device)'))
        self.assertLess(capture.index('android_ready(device)'),capture.index('anrs.start()'))
        self.assertLess(capture.index('anrs.start()'),capture.index('startup(app, out'))

    def test_failed_first_gate_has_diagnostics_and_no_service_mutation(self):
        error=subprocess.CalledProcessError(1,['android_ready.py','--serial',DEVICE])
        with patch.object(review,'read',side_effect=self.fake_read), \
                patch.object(review,'android_ready',side_effect=error) as gate, \
                patch.object(review,'diagnostics') as diagnostics:
            with self.assertRaises(subprocess.CalledProcessError) as caught:
                review.emulator(self.out)
            self.assertIs(caught.exception,error)
            gate.assert_called_once()
            diagnostics.assert_called_once_with(list(ADB),self.out)
            self.assertFalse(any('wm' in c or 'settings' in c for c in self.commands))
            self.assertIn('preconfiguration-readiness',(self.out/'failure.txt').read_text())

    def test_failed_image_gate_does_not_mutate_display_or_install(self):
        error=ValueError('wrong stock guest image')
        self.image.side_effect=error
        with patch.object(review,'read',side_effect=self.fake_read), \
                patch.object(review,'android_ready',side_effect=self.observe), \
                patch.object(review,'diagnostics') as diagnostics:
            with self.assertRaises(ValueError) as caught:
                review.emulator(self.out)
            self.assertIs(caught.exception,error)
            self.image.assert_called_once()
            diagnostics.assert_called_once_with(list(ADB),self.out)
            self.assertFalse(any('wm' in c or 'settings' in c for c in self.commands))
            self.assertIn('motion-image-identity',(self.out/'failure.txt').read_text())

    def test_real_density_exit224_remains_terminal_and_is_preserved(self):
        self.failure=True
        with patch.object(review,'read',side_effect=self.fake_read), \
                patch.object(review,'android_ready',side_effect=self.observe), \
                patch.object(review,'diagnostics') as diagnostics:
            with self.assertRaises(subprocess.CalledProcessError) as caught:
                review.emulator(self.out)
            self.assertEqual(caught.exception.returncode,224)
            diagnostics.assert_called_once_with(list(ADB),self.out)
            self.assertEqual(self.commands.count((*ADB,'shell','wm','density','400')),1)
            self.assertIn('display-configuration',(self.out/'failure.txt').read_text())
            self.assertIn('224',(self.out/'failure.txt').read_text())

    def test_broken_pipe_or_anr_diagnostic_error_cannot_mask_original(self):
        error=subprocess.CalledProcessError(224,['adb','shell','wm','density','400'])
        with patch.object(review,'read',side_effect=self.fake_read), \
                patch.object(review,'android_ready',side_effect=error), \
                patch.object(review,'diagnostics',side_effect=RuntimeError('diagnostic unavailable')):
            with self.assertRaises(subprocess.CalledProcessError) as caught:
                review.emulator(self.out)
            self.assertIs(caught.exception,error)
            self.assertIn('224',(self.out/'failure.txt').read_text())

    def test_retained_anr_diagnostic_is_untruncated_and_bounded(self):
        raw=b'--------- beginning of events\nI am_anr : '+b'x'*900+b'\n'
        with patch.object(review,'read',side_effect=subprocess.CalledProcessError(1,['dumpsys'])), \
                patch.object(review.subprocess,'check_output',return_value=raw) as command:
            review.diagnostics(list(ADB),self.out)
            self.assertEqual((self.out/'anr-retained.log').read_bytes(),raw)
            command.assert_called_once_with([*ADB,'shell','logcat','-b','events','-d','-s','am_anr'],timeout=8)

    def test_unverified_or_ambiguous_target_never_receives_device_queries(self):
        for listing in ('List of devices attached\nphysical-phone device',
                        f'List of devices attached\n{DEVICE} device\nother offline'):
            with self.subTest(listing=listing), \
                    patch.object(review,'read',return_value=listing) as read, \
                    patch.object(review,'android_ready') as gate, \
                    patch.object(review,'diagnostics') as diagnostics:
                with self.assertRaises(ValueError):review.emulator(self.out)
                self.assertEqual(read.call_args.args,('adb','devices'))
                self.assertEqual(read.call_args.kwargs['timeout'],8)
                gate.assert_not_called()
                diagnostics.assert_not_called()
                self.assertIn('device-identity',(self.out/'failure.txt').read_text())

    def test_readiness_subprocess_is_bounded_on_exact_serial_and_never_retries(self):
        error=subprocess.CalledProcessError(1,['android_ready.py','--serial',DEVICE])
        with patch.object(review.subprocess,'run',side_effect=error) as execute:
            with self.assertRaises(subprocess.CalledProcessError) as caught:
                review.android_ready(DEVICE)
            self.assertIs(caught.exception,error)
            execute.assert_called_once_with([sys.executable,ROOT/'scripts/acceptance/android_ready.py',
                                             '--serial',DEVICE],check=True,timeout=120)
            execute.reset_mock()
            with self.assertRaises(ValueError):review.android_ready('physical-phone')
            execute.assert_not_called()

    def test_anr_query_failure_is_not_interpreted_as_clean_boot(self):
        event_query=('logcat','-b','events','-d','-s','am_anr')
        error=subprocess.CalledProcessError(1,[*ADB,'shell',*event_query])
        calls=[]
        def read(*command):
            calls.append(command)
            if command==('getprop','sys.boot_completed'):return '1'
            if command==('dumpsys','window','displays'):
                return 'mCurrentFocus=Window{u0 com.google.android.apps.nexuslauncher/.Home}'
            self.assertEqual(command,event_query)
            raise error
        with self.assertRaises(subprocess.CalledProcessError) as caught:
            ready.wait(read,now=lambda:0,sleep=lambda _:self.fail('Do not retry failed ANR witness'))
        self.assertIs(caught.exception,error)
        self.assertEqual(calls.count(event_query),1)

    def test_readiness_explicit_serial_and_bounded_nonmutating_commands(self):
        with patch.object(ready.subprocess,'check_output',return_value='1\n') as execute, \
                patch.object(ready,'wait',side_effect=lambda read:read('getprop','sys.boot_completed')), \
                patch.dict(os.environ,{},clear=True):
            ready.main(['--serial',DEVICE])
            self.assertTrue(execute.call_args_list)
            for call in execute.call_args_list:
                self.assertEqual(call.args[0][:4],[*ADB,'shell'])
                self.assertEqual(call.kwargs['timeout'],8)
            execute.reset_mock()
            with self.assertRaises(SystemExit):ready.main(['--serial','physical-phone'])
            execute.assert_not_called()
