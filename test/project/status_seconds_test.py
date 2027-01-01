"""Offline unit checks. No test output is a native capture."""
import os
from pathlib import Path
import sys
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'scripts/video'))
import launch_clock as c


@patch.dict(os.environ, GITHUB_ACTIONS='true', RUNNER_ENVIRONMENT='github-hosted')
class StatusSecondsTest(unittest.TestCase):
    avd = 'Journal_Pixel10_AppScreens'
    adb = ['adb','-s','emulator-5554']

    def test_restore_after_success_and_failure(self):
        for prior in ('null','0','1'):
            for fails in (True,False):
                with self.subTest(prior=prior,fails=fails):
                    current = [prior]
                    writes = []
                    def shell(*command,timeout):
                        self.assertEqual(list(command[:4]),self.adb+['shell'])
                        tail = command[4:]
                        if tail[0] != 'settings':
                            return {('getprop','ro.boot.qemu.avd_name'):self.avd,
                                    ('getprop','ro.build.version.sdk'):'36',
                                    ('am','get-current-user'):'0'}[tail]
                        self.assertEqual(tail[1:3],('--user','0'))
                        self.assertEqual(tail[4:6],('secure','clock_seconds'))
                        if tail[3]=='get':
                            return current[0]
                        writes.append(tail[3])
                        current[0] = 'null' if tail[3]=='delete' else tail[6]
                    try:
                        with c.seconds_on_avd(self.adb,shell) as state:
                            self.assertEqual(current[0],'1')
                            if fails:
                                raise TimeoutError('recorder')
                    except TimeoutError:
                        self.assertTrue(fails)
                    c.clock_receipt(state)
                    self.assertEqual(current,[prior])
                    self.assertEqual(writes, [] if prior=='1' else
                                     ['put','delete' if prior=='null' else 'put'])

    def test_never_targets_hardware_or_changes_unexpected_settings(self):
        for args in (['adb','-s','device'],['adb','-s','emulator-55 extra']):
            shell = Mock()
            with self.assertRaises(ValueError), c.seconds_on_avd(args,shell):
                self.fail()
            shell.assert_not_called()
        for replies in (['0'],[self.avd,'35'],[self.avd,'36','1'],[self.avd,'36','0','bad']):
            shell = Mock(side_effect=replies)
            with self.assertRaises(ValueError),c.seconds_on_avd(self.adb,shell):
                self.fail()
            self.assertTrue(all('put' not in args.args and 'delete' not in args.args
                                for args in shell.call_args_list))

    def test_reject_failed_set_or_restore(self):
        for active,reset in [('0','null'), ('1','1')]:
            shell = Mock(side_effect=[self.avd,'36','0','null','',active,'',reset])
            with self.assertRaises(ValueError), c.seconds_on_avd(self.adb,shell):
                pass
            self.assertIn('delete',shell.call_args_list[-2].args)
            with self.assertRaises(ValueError):
                c.clock_receipt(dict(previous='null',during=active,restored=reset))

    def test_status_parser_requires_two_separate_tail_changes(self):
        # Byte arrays exercise the mask comparison only, never written to media.
        def mask(tail,prefix=1):
            v = bytearray(104*30)
            for y in range(4,14):
                for x in [prefix,tail]:
                    v[104*y+x:104*y+x+4] = b'\xff'*4
            return bytes(v)
        a,b,d = mask(65),mask(72),mask(80)
        ns = 1_000_000_000
        self.assertEqual(c.status_changes(a+b+d,[0,ns,2*ns]),[0,1,2])
        for raw in (a*3,a+a+b,a+b+mask(80,20),a+b):
            with self.assertRaises(ValueError):
                c.status_changes(raw,[0,ns,2*ns])
        with self.assertRaises(ValueError):
            c.status_changes(a+b+d,[0,ns,4*ns])
