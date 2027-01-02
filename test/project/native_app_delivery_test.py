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

    def test_android_platform_unavailable_requires_independent_proof(self):
        with patch.dict(os.environ, NATIVE_GATE_NONCE='19-2'):
            modern=dict(sdk=37, buildId='CI_SYSTEM',manifestPromotion=True,ordinaryPermission=True,
                        ordinaryEnabled=True, modernFields=True,distinctControl=True,channelImportance=2,
                        eligibleShape=True,legacyEligible=False,promotionPermission=True,
                        productionEligibility=True,productionPermission=True)
            item=dict(ok=True, stage='clean', os='android', nonce='19-2', trackingSupported=True,
                      trackingPosted=True, androidEligibility=modern)
            self.assertEqual(gate.validate(item,'clean','pixel_tablet'),item)
            for k,v in [('modernFields',False),('manifestPromotion',False),('ordinaryPermission',False),
                        ('ordinaryEnabled',False),('channelImportance',1),('distinctControl',False),
                        ('productionEligibility',False),('promotionPermission',False),('sdk',36)]:
                with self.subTest(k=k),self.assertRaises(ValueError):
                    gate.validate(dict(item,androidEligibility=dict(modern,**{k:v})),'clean','pixel_tablet')
            with self.assertRaises(ValueError): gate.validate(dict(item,trackingPosted=False),'clean','pixel_tablet')
            legacy=dict(modern,sdk=36,eligibleShape=False,productionEligibility=False,legacyEligible=True)
            unavailable=dict(item,stage='upgrade',androidEligibility=legacy,trackingPosted=False)
            self.assertEqual(gate.validate(unavailable,'upgrade','pixel_6'),unavailable)
            for changed in [dict(legacy,legacyEligible=False),dict(legacy,modernFields=False),
                            dict(legacy,ordinaryPermission=False),dict(legacy,productionEligibility=True)]:
                with self.assertRaises(ValueError): gate.validate(dict(unavailable,androidEligibility=changed),'upgrade','pixel_6')
            with self.assertRaises(ValueError):
                gate.validate(dict(item,androidEligibility=dict(legacy,sdk=37),trackingPosted=False),'clean','pixel_tablet')

    def test_android_sdk_tool_discovery_without_path(self):
        from scripts.release import native_android as sdk
        def write_tool(path, body):
            path.parent.mkdir(parents=True,exist_ok=True)
            path.write_text('#!/bin/sh\n'+body+'\n'); path.chmod(0o755)
            return path
        with tempfile.TemporaryDirectory() as folder, patch.dict(os.environ, {'ANDROID_HOME':'','ANDROID_SDK_ROOT':''}):
            root=Path(folder).resolve()
            with self.assertRaises(RuntimeError): sdk.sdk_root()
            with patch.dict(os.environ, ANDROID_HOME=str(root), ANDROID_SDK_ROOT=str(root)):
                self.assertEqual(sdk.sdk_root(),root)
                with self.assertRaises(RuntimeError): sdk.ensure_build_tools()
                first=write_tool(root/'cmdline-tools/19.0/bin/sdkmanager','exit 1')
                self.assertEqual(sdk.sdkmanager(root),first)
                second=write_tool(root/'cmdline-tools/20.0/bin/sdkmanager','exit 1')
                with self.assertRaises(RuntimeError): sdk.sdkmanager(root)
                latest=write_tool(root/'cmdline-tools/latest/bin/sdkmanager','exit 1')
                self.assertEqual(sdk.sdkmanager(root),latest)
                latest.chmod(0o644)
                with self.assertRaises(RuntimeError): sdk.sdkmanager(root)
                second.chmod(0o644)
                self.assertEqual(sdk.sdkmanager(root),first)
            other=root/'other'; other.mkdir()
            with patch.dict(os.environ, ANDROID_HOME=str(root), ANDROID_SDK_ROOT=str(other)):
                with self.assertRaises(RuntimeError): sdk.sdk_root()

    def test_verified_build_tools_skip_and_install_real_sdk_root(self):
        from scripts.release import native_android as sdk
        def write_tool(path, body):
            path.parent.mkdir(parents=True,exist_ok=True)
            path.write_text('#!/bin/sh\n'+body+'\n'); path.chmod(0o755)
        with tempfile.TemporaryDirectory() as folder, patch.dict(os.environ, {'ANDROID_HOME':folder,'ANDROID_SDK_ROOT':''}):
            root=Path(folder).resolve(); tools=root/'build-tools/37.0.0'
            tools.mkdir(parents=True)
            (tools/'source.properties').write_text('Pkg.UserSrc=false\nPkg.Revision=37.0.0\n')
            write_tool(tools/'aapt',"printf '%s\\n' 'Android Asset Packaging Tool, v0.2-15087165'")
            write_tool(tools/'apksigner',"printf '%s\\n' '0.9'")
            # No sdkmanager exists and PATH is irrelevant; skip only if both
            # installed tools actually run and package metadata is exact.
            sdk.ensure_build_tools()
            (tools/'source.properties').write_text('Pkg.Revision=36.0.0\n')
            with self.assertRaises(RuntimeError): sdk.ensure_build_tools()
            manager=root/'cmdline-tools/latest/bin/sdkmanager'; stamp=root/'installed'
            write_tool(manager,f"test \"$1\" = {shlex.quote('--sdk_root='+str(root))} || exit 1\n"
                       "test \"$2\" = --install || exit 1\n"
                       "test \"$3\" = 'build-tools;37.0.0' || exit 1\n"
                       f"printf 'Pkg.Revision=37.0.0\\n' > {shlex.quote(str(tools/'source.properties'))}\n"
                       f"printf installed > {shlex.quote(str(stamp))}")
            sdk.ensure_build_tools(); self.assertEqual(stamp.read_text(),'installed')
            # An installer exiting zero despite missing/nonexecutable tools
            # does not get to manufacture a successful verification.
            (tools/'apksigner').chmod(0o644)
            with self.assertRaises(RuntimeError): sdk.ensure_build_tools()
            write_tool(tools/'apksigner','printf bogus')
            with self.assertRaises(ValueError): sdk.ensure_build_tools()

    def test_exact_single_verified_test_signer_and_scheme(self):
        from scripts.release.native_android import signed_fingerprint
        cert='a'*64
        report='Verifies\nVerified using v2 scheme (APK Signature Scheme v2): true\nNumber of signers: 1\nV3.0 Signer: certificate SHA-256 digest: '+cert
        self.assertEqual(signed_fingerprint(report),cert)
        for bad in (report.replace('signers: 1','signers: 2'),report.replace('true','false'),
                    report.replace('Verifies','DOES NOT VERIFY'),report+'\nV2 Signer: certificate SHA-256 digest: '+'c'*64,
                    report+'\nSigner #1 lineage: present'):
            with self.assertRaises(ValueError): signed_fingerprint(bad)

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
