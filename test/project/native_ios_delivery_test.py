"""Portable lifecycle orchestration regressions, never native Simulator evidence."""
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from scripts.release import native_app as gate, native_ios as ios

UDID = '48888E45-074E-4B08-852D-DC7EC8560692'
OTHER = '11111111-2222-3333-4444-555555555555'
NONCE = '53203653819-1'
HEAD = '4c9fca11ddc92a33fc2ddddbb0e101ef74e0930d'


class NativeIOS(unittest.TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory();self.addCleanup(temp.cleanup)
        self.root=Path(temp.name)
        self.base=self.root/'CoreSimulator'/'Devices'/UDID/'data'/'Containers'
        self.installed=self.base/'Bundle'/'Application'/OTHER/'Runner.app'
        self.data=self.base/'Data'/'Application'/OTHER
        (self.data/'tmp').mkdir(parents=True)
        self.apppaths={}
        for stage,version in [('baseline','1'),('upgrade','2'),('clean','2')]:
            app=self.root/stage/'build/ios/iphonesimulator/Runner.app';app.mkdir(parents=True)
            (app/'Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier':ios.PACKAGE,
                'CFBundleVersion':version,'CFBundleExecutable':'Runner',
                'CFBundleSupportedPlatforms':['iPhoneSimulator']}))
            (app/'Runner').write_bytes(b'executable-'+stage.encode())
            (app/ios.KERNEL).parent.mkdir(parents=True)
            (app/ios.KERNEL).write_bytes(b'prebuilt-probe-'+stage.encode())
            self.apppaths[stage]=app
        self.calls=[];self.launch_result=ios.PACKAGE+': 12345';self.mutate_install=False
        self.foreign_container=None;self.fail_action=None;self.write_actual_marker=False
        self.bad_nonce=False;self.clock=0

    def native_run(self,*args,**kw):
        self.calls.append((args,kw))
        if args[:2]==('git','rev-parse'):return HEAD
        if args[:4]==('xcrun','simctl','list','--json'):
            return json.dumps({'runtimes':[dict(version='27.1',isAvailable=True,
                identifier='com.apple.CoreSimulator.SimRuntime.iOS-27-1',
                supportedDeviceTypes=[dict(name='iPhone 17',identifier='model')])]})
        if args[:3]==('xcrun','simctl','create'):return UDID
        self.assertEqual(args[:2],('xcrun','simctl'));self.assertEqual(args[3],UDID)
        action=args[2]
        if self.fail_action==action:raise subprocess.TimeoutExpired(args,kw['timeout'],output=b'partial native reply')
        if action in ('boot','bootstatus','terminate'):return ''
        if action=='install':
            if self.installed.exists():shutil.rmtree(self.installed)
            shutil.copytree(args[-1],self.installed)
            if self.mutate_install:(self.installed/ios.KERNEL).write_bytes(b'foreign kernel')
            return ''
        if action=='get_app_container':
            self.assertEqual(args[4],ios.PACKAGE)
            if args[5]=='app':return str(self.installed)
            if args[5]=='data':return str(self.foreign_container or self.data)
        if action=='launch':
            self.assertEqual(args[4:],(ios.PACKAGE,*ios.DEBUG_ARGS))
            if self.write_actual_marker:
                stage='baseline' if plistlib.loads((self.installed/'Info.plist').read_bytes())['CFBundleVersion']=='1' else 'upgrade'
                value=dict(ok=True,os='ios',nonce='wrong' if self.bad_nonce else NONCE,
                           stage=stage,trackingSupported=None if stage=='baseline' else False)
                (self.data/'tmp'/ios.marker_name(NONCE,stage)).write_text(json.dumps(value))
            return self.launch_result
        self.fail(repr(args))

    def launch(self,stage='baseline',**kwargs):
        return ios.launch_prebuilt(self.native_run,UDID,self.apppaths[stage],stage,NONCE,**kwargs)

    def count(self,action):return sum(args[:3]==('xcrun','simctl',action) for args,_ in self.calls)

    def test_exact_native_install_launch_once_with_pinned_actual_flags_and_hashes(self):
        proof=self.launch();self.assertEqual(proof.udid,UDID);self.assertEqual(proof.pid,12345)
        self.assertEqual(proof.identity,ios.bundle_identity(self.apppaths['baseline'],'baseline'))
        self.assertEqual(proof.identity,ios.bundle_identity(self.installed,'baseline'))
        self.assertEqual(self.count('install'),1);self.assertEqual(self.count('launch'),1)
        self.assertEqual(self.count('get_app_container'),2);self.assertEqual(self.count('uninstall'),0)
        self.assertEqual(ios.DEBUG_ARGS,('--enable-dart-profiling','--disable-vm-service-publication',
                                        '--enable-checked-mode','--verify-entry-points'))
        self.assertTrue(all(0<kw['timeout']<=300 for _,kw in self.calls))
        self.assertEqual(proof.data_container,self.data)
        self.assertNotIn(str(self.data),json.dumps(proof.receipt()))
        self.assertFalse((self.data/'tmp'/ios.marker_name(NONCE,'baseline')).exists())

    def test_upgrade_uses_real_predecessor_installed_bundle_on_same_device_no_uninstall(self):
        first=self.launch();second=self.launch('upgrade',previous=first)
        self.assertEqual(self.count('install'),2);self.assertEqual(self.count('launch'),2)
        self.assertEqual(self.count('uninstall'),0);self.assertEqual(second.data_container,first.data_container)
        self.assertEqual(second.identity['nativeVersion'],'2');self.assertNotEqual(second.identity['kernelSHA256'],first.identity['kernelSHA256'])
        with self.assertRaises(ValueError):self.launch('upgrade')
        self.assertEqual(self.count('install'),2)

    def test_wrong_predecessor_and_wrong_stage_build_no_install(self):
        first=self.launch();(self.installed/ios.KERNEL).write_bytes(b'stale baseline')
        with self.assertRaisesRegex(ValueError,'baseline changed'):self.launch('upgrade',previous=first)
        self.assertEqual(self.count('install'),1)
        with self.assertRaisesRegex(ValueError,'Wrong Apple native bundle identity'):
            ios.launch_prebuilt(self.native_run,UDID,self.apppaths['baseline'],'clean',NONCE)
        self.assertEqual(self.count('install'),1)

    def test_wrong_installed_hash_and_foreign_paths_reject_before_launch(self):
        self.mutate_install=True
        with self.assertRaisesRegex(ValueError,'differs'):self.launch()
        self.assertEqual(self.count('install'),1);self.assertEqual(self.count('launch'),0)
        self.mutate_install=False
        foreign=self.root/'CoreSimulator'/'Devices'/OTHER/'data'/'Containers'/'Data'/'Application'/'99999999-9999-9999-9999-999999999999'
        foreign.mkdir(parents=True);self.foreign_container=foreign
        with self.assertRaisesRegex(ValueError,'different device'):self.launch()
        self.assertEqual(self.count('launch'),0)
        for bad in ('booted','all',''):
            with self.assertRaises(ValueError):ios.disposable_udid(bad)

    def test_stale_marker_and_symlink_not_reused(self):
        marker=self.data/'tmp'/ios.marker_name(NONCE,'baseline');marker.write_text('stale')
        with self.assertRaisesRegex(ValueError,'existed'):self.launch()
        self.assertEqual(self.count('launch'),0);marker.unlink()
        other=self.root/'foreign';other.write_text('private fixture')
        marker.symlink_to(other)
        with self.assertRaisesRegex(ValueError,'existed'):self.launch()
        with self.assertRaises(OSError):ios.read_marker(self.data,marker.name)
        self.assertEqual(self.count('launch'),0);self.assertEqual(other.read_text(),'private fixture')

    def test_actual_launch_error_wrong_pid_and_timeout_never_create_success(self):
        self.launch_result=ios.PACKAGE+': 0'
        with self.assertRaisesRegex(ValueError,'process identity'):self.launch()
        self.assertEqual(self.count('launch'),1)
        self.fail_action='install'
        with self.assertRaises(subprocess.TimeoutExpired):self.launch()
        self.assertEqual(self.count('launch'),1);self.assertEqual(self.count('install'),2)

    def test_shared_budget_no_late_success_or_new_stage(self):
        original=self.native_run
        def late(*args,**kw):
            result=original(*args,**kw);self.clock += 301
            return result
        with self.assertRaises(TimeoutError):
            ios.launch_prebuilt(late,UDID,self.apppaths['baseline'],'baseline',NONCE,clock=lambda:self.clock)
        self.assertEqual(self.count('install'),1);self.assertEqual(self.count('launch'),0)

    def test_marker_read_is_exact_bounded_no_other_file(self):
        marker=self.data/'tmp'/ios.marker_name(NONCE,'baseline')
        self.assertIsNone(ios.read_marker(self.data,marker.name));marker.write_text('actual fixture')
        self.assertEqual(ios.read_marker(self.data,marker.name),'actual fixture')
        marker.write_bytes(b'a'*(ios.MAX_RECEIPT_BYTES+1))
        with self.assertRaises(ValueError):ios.read_marker(self.data,marker.name)
        with self.assertRaises(ValueError):ios.read_marker(self.data,'../unrelated')

    def execute(self):
        self.write_actual_marker=True
        stages=[(s,self.root/s) for s in ('baseline','upgrade')]
        with patch.object(gate,'ROOT',self.root),patch.object(gate,'stages',return_value=stages), \
                patch.object(gate,'run',side_effect=self.native_run),patch.object(gate.subprocess,'run') as cleanup, \
                patch.dict(os.environ,NATIVE_GATE_NONCE=NONCE,EXPECTED_SHA=HEAD):
            try:return gate.execute('iPhone')
            finally:cleanup.assert_called_once_with(['xcrun','simctl','delete',UDID],timeout=30,check=False)

    def test_execute_preserves_independent_real_probe_validation_terminate_and_stage_order(self):
        self.execute()
        proof=json.loads((self.root/'evidence/iPhone.json').read_text())
        self.assertEqual(proof['source'],HEAD);self.assertEqual(proof['baseline'],gate.BASE)
        self.assertEqual([x['stage'] for x in proof['results']],['baseline','upgrade'])
        self.assertEqual([x['appleInstall']['installed']['nativeVersion'] for x in proof['results']],['1','2'])
        self.assertEqual([x['appleInstall']['device'] for x in proof['results']],[UDID,UDID])
        self.assertEqual(self.count('install'),2);self.assertEqual(self.count('launch'),2);self.assertEqual(self.count('terminate'),2)
        self.assertEqual(self.count('uninstall'),0)
        self.assertFalse(any(args[:2]==('flutter','run') for args,_ in self.calls))

    def test_invalid_app_receipt_never_produces_evidence_or_starts_upgrade(self):
        self.bad_nonce=True
        with self.assertRaisesRegex(ValueError,'result mismatch'):self.execute()
        self.assertEqual(self.count('install'),1);self.assertEqual(self.count('launch'),1)
        self.assertFalse((self.root/'evidence/iPhone.json').exists())
