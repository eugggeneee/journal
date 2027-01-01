import os
from pathlib import Path
import shlex
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from scripts.release import native_app as gate

class NativeApp(unittest.TestCase):
    def test_receipt_must_be_this_exact_platform_stage_and_run(self):
        with patch.dict(os.environ, NATIVE_GATE_NONCE='19-2'):
            seed=dict(ok=True, stage='baseline',os='ios',nonce='19-2',trackingSupported=None)
            self.assertEqual(gate.validate(seed,'baseline','iPhone'),seed)
            cur=dict(seed,stage='upgrade',trackingSupported=False)
            self.assertEqual(gate.validate(cur,'upgrade','iPhone'),cur)
            for key, v in [('stage','clean'),('os','android'),('ok',False),('nonce','19-1'),('trackingSupported',None)]:
                with self.subTest(key=key),self.assertRaises(ValueError):
                    gate.validate(dict(cur,**{key:v}),'upgrade','iPhone')

    def test_avd_is_one_online_disposable_emulator(self):
        first='List of devices attached\n'
        self.assertEqual(gate.single_emulator(first+'emulator-5554\tdevice'),'emulator-5554')
        for bad in ['', 'emulator-5554 offline', 'phone-2 device', 'emulator-5554 device\nemulator-5556 device']:
            with self.subTest(bad=bad),self.assertRaises(RuntimeError):gate.single_emulator(first+bad)

    def test_preinstall_health_and_real_inplace_state(self):
        reply=lambda text: lambda *a,**k:text
        gate.require_package_state(reply(''),False)
        gate.require_package_state(reply('package:'+gate.PKG),True)
        for before in [('package:'+gate.PKG,False),('',True),('Error: no package service',False)]:
            with self.subTest(before=before),self.assertRaises(RuntimeError):gate.require_package_state(reply(before[0]),before[1])
        gate.require_android_health(reply('I am_crash : [0,123,example.other.app,1]'))
        for event in ['I am_anr : [0,12,com.android.systemui]', 'I am_crash: [0,12,eugggeneee.journal,0]', 'I am_crash: [0,12,eugggeneee.journal:background,0]']:
            with self.subTest(event=event),self.assertRaises(RuntimeError):gate.require_android_health(reply(event))

    def test_android_retired_native_data_migration_exact_files_and_neighbor(self):
        # Execute the very same remote shell body in a private temp directory.
        # Simulated deletion is NOT evidence that Android itself migrated.
        with tempfile.TemporaryDirectory() as root, patch.dict(os.environ, NATIVE_GATE_NONCE='19-2'):
            shared=Path(root)/'shared_prefs'; shared.mkdir()
            unrelated=shared/'unrelated.xml'; unrelated.write_text('leave intact')
            def adb(*args, **kw):
                self.assertEqual(args[0],'shell')
                words=shlex.split(args[1]); self.assertEqual(words[:4],['run-as',gate.PKG,'sh','-c'])
                return subprocess.run(words[2:],cwd=root,check=True,text=True,capture_output=True,
                                      timeout=kw['timeout']).stdout.strip()
            gate.native_preferences(adb,seed=True)
            expected='<map><string name="nativeGate">19-2</string></map>'
            files=[shared/n for n in gate.ANDROID_FIXTURE_FILES]
            self.assertEqual(len(files),8)
            for f in files: self.assertEqual(f.read_text(),expected)
            neighbor=shared/gate.ANDROID_NEIGHBOR
            self.assertEqual(neighbor.read_text(),expected)
            # Even one surviving backup must reject the entire receipt.
            for f in files[:-1]: f.unlink()
            with self.assertRaises(subprocess.CalledProcessError): gate.native_preferences(adb,seed=False)
            files[-1].unlink()
            gate.native_preferences(adb,seed=False)
            neighbor.write_text('changed')
            with self.assertRaises(subprocess.CalledProcessError): gate.native_preferences(adb,seed=False)
            self.assertEqual(unrelated.read_text(),'leave intact')

    def test_only_compatible_available_apple_runtime(self):
        device={'name':'iPhone 17','identifier':'test-iphone'}
        def runtime(ver,available,dev):
            return dict(version=ver,isAvailable=available,identifier='x.SimRuntime.iOS-'+ver,supportedDeviceTypes=dev)
        inventory={'runtimes':[runtime('27.0',False,[device]),runtime('26.2',True,[device]),runtime('31.1',True,[])]}
        self.assertEqual(gate.simulator_type(inventory,'iPhone'),('test-iphone','x.SimRuntime.iOS-26.2'))
        with self.assertRaises(RuntimeError):gate.simulator_type(inventory,'iPad')

    def test_cold_and_upgrade_paths_are_distinct(self):
        self.assertEqual([x for x,_ in gate.stages('pixel_6')],['baseline','upgrade'])
        self.assertEqual([x for x,_ in gate.stages('iPhone')],['baseline','upgrade'])
        for name in ['pixel_tablet','iPad']:
            self.assertEqual(gate.stages(name),[('clean',gate.ROOT)])


class AndroidInstallerManifest(unittest.TestCase):
    def test_registration_and_protection_at_packaging_boundary(self):
        from scripts.release.installer_identity import android_components
        names = ('android.permission.POST_NOTIFICATIONS', 'android.permission.POST_PROMOTED_NOTIFICATIONS',
                 'com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver',
                 'com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver')
        text = '\n'.join('  E: permission\n    A: android:name(0x1)="'+n+'"' for n in names)
        receiver = ('  E: receiver (line=10)\n    A: android:name(0x1)="eugggeneee.journal.LessonTrackingEvents"\n'
                    '    A: android:exported(0x2)=(type 0x12)0x0\n')
        app=('  E: application (line=3)\n    A: android:name(0x1)="eugggeneee.journal.LessonTrackingApplication"\n')
        android_components(text+'\n'+app+receiver)
        for t in (text, text+'\n'+receiver, text+'\n'+app.replace('E: application','E: activity')+receiver,
                  text+'\n'+app.replace('LessonTrackingApplication','OtherApplication')+receiver,
                  text+'\n'+app+receiver.replace(')0x0',')0x1'), text+'\n'+app+receiver*2,
                  text+'\n'+app+receiver+'    A: android:name(0x1)="android.appwidget.provider"'):
            with self.subTest(t=t[-60:]),self.assertRaises(ValueError):android_components(t)
