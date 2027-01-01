"""Portable tests of the split launch archive. No fixture is native iPhone evidence."""
import hashlib
import io
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch,Mock
import zipfile

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/video'))


class IOSLaunchHandoffTest(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory();self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name)
        self.bundle=self.root/'Runner.app';self.bundle.mkdir()
        self.ctx=dict(source='b'*40,recipe='a'*40,side='baseline',run='33',attempt='2')
        self.make_file('Info.plist',plistlib.dumps(dict(CFBundleIdentifier='eugggeneee.journal',
            CFBundleExecutable='Runner',CFBundleSupportedPlatforms=['iPhoneSimulator'],CFBundleVersion='104')))
        self.make_file('Runner',b'\xcf\xfa\xed\xfetest-runner',0o755)
        self.make_file('Frameworks/App.framework/App',b'\xcf\xfa\xed\xfeapp-engine',0o755)
        self.make_file('Frameworks/App.framework/flutter_assets/kernel_blob.bin',b'fixture-kernel')
        self.make_file('Frameworks/Flutter.framework/Versions/A/Flutter',b'\xcf\xfa\xed\xfeflutter-engine',0o755)
        self.make_file('Frameworks/Flutter.framework/Versions/A/Resources/Info.plist',b'test-resource')
        framework=self.bundle/'Frameworks/Flutter.framework'
        (framework/'Versions/Current').symlink_to('A')
        (framework/'Flutter').symlink_to('Versions/Current/Flutter')
        (framework/'Resources').symlink_to('Versions/Current/Resources')
        (framework/'Versions/A/Resources/kernel').symlink_to('../../../../App.framework/flutter_assets/kernel_blob.bin')
        framework.chmod(0o750)

    def make_file(self,name,contents,mode=0o644):
        p=self.bundle/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(contents);p.chmod(mode)

    def test_exact_tar_restores_regular_bytes_permissions_and_safe_framework_symlinks(self):
        import ios_launch_handoff as h
        entries=h.bundle_tree(self.bundle)
        archive=self.root/'Runner.app.tar'
        h.write_tar(self.bundle,archive,entries)
        self.assertEqual(h.archive_tree(archive),entries)
        dest=self.root/'consumer';dest.mkdir()
        restored=h.restore_tar(archive,dest,entries)
        self.assertEqual(h.bundle_tree(restored),entries)
        self.assertEqual((restored/'Runner').stat().st_mode&0o777,0o755)
        framework=restored/'Frameworks/Flutter.framework'
        self.assertEqual(framework.stat().st_mode&0o777,0o750)
        self.assertEqual(os.readlink(framework/'Versions/Current'),'A')
        self.assertEqual((framework/'Flutter').read_bytes(),b'\xcf\xfa\xed\xfeflutter-engine')
        self.assertEqual((framework/'Versions/A/Resources/kernel').read_bytes(),b'fixture-kernel')
        with self.assertRaises(ValueError):h.restore_tar(archive,dest,entries)
        (restored/'Runner').chmod(0o644)
        self.assertNotEqual(h.bundle_tree(restored),entries)
        (restored/'Runner').chmod(0o755);(restored/'Runner').write_bytes(b'changed')
        self.assertNotEqual(h.bundle_tree(restored),entries)

    def add_member(self,tar,name,kind=tarfile.REGTYPE,target='',payload=b'bad',mode=0o644):
        info=tarfile.TarInfo(name);info.type=kind;info.mode=mode;info.linkname=target
        info.size=len(payload) if kind==tarfile.REGTYPE else 0
        tar.addfile(info,io.BytesIO(payload) if kind==tarfile.REGTYPE else None)

    def test_forbidden_archive_paths_types_collision_links_and_hidden_tail(self):
        import ios_launch_handoff as h
        cases=[('absolute','/Runner.app/x',tarfile.REGTYPE,''),('traversal','Runner.app/../x',tarfile.REGTYPE,''),
               ('backslash','Runner.app/a\\b',tarfile.REGTYPE,''),('duplicate','Runner.app/a',tarfile.REGTYPE,''),
               ('case','Runner.app/A',tarfile.REGTYPE,''),('nfc','Runner.app/é',tarfile.REGTYPE,''),
               ('hardlink','Runner.app/hard',tarfile.LNKTYPE,'Runner.app/a'),('device','Runner.app/device',tarfile.CHRTYPE,''),
               ('escape','Runner.app/link',tarfile.SYMTYPE,'../outside'),('absolute-link','Runner.app/link',tarfile.SYMTYPE,'/tmp/outside'),
               ('link-parent','Runner.app/link/child',tarfile.REGTYPE,''),('missing-parent','Runner.app/lost/child',tarfile.REGTYPE,''),
               ('dangling','Runner.app/dangling',tarfile.SYMTYPE,'missing'),('cycle','Runner.app/cycle',tarfile.SYMTYPE,'cycle'),
               ('setuid','Runner.app/setuid',tarfile.REGTYPE,''),('pax','Runner.app/../escaped',tarfile.REGTYPE,'')]
        for label,name,kind,target in cases:
            with self.subTest(label=label):
                archive=self.root/(label+'.tar');dest=self.root/label;dest.mkdir()
                with tarfile.open(archive,'w',format=tarfile.PAX_FORMAT) as tar:
                    self.add_member(tar,'Runner.app',tarfile.DIRTYPE,mode=0o755)
                    self.add_member(tar,'Runner.app/a')
                    if label=='nfc':self.add_member(tar,'Runner.app/e\u0301')
                    if label=='link-parent':self.add_member(tar,'Runner.app/link',tarfile.SYMTYPE,'a',mode=0o777)
                    self.add_member(tar,name,kind,target,mode=0o4755 if label=='setuid' else 0o777 if kind==tarfile.SYMTYPE else 0o644)
                with self.assertRaises(ValueError):
                    entries=h.archive_tree(archive)
                    h.restore_tar(archive,dest,entries)
                self.assertFalse((self.root/'outside').exists())
        for label,headers in (('pax-escape',{'path':'Runner.app/../escaped'}),('oversized-pax',{'path':'Runner.app/'+'x'*65536})):
            archive=self.root/(label+'.tar')
            with tarfile.open(archive,'w',format=tarfile.PAX_FORMAT) as tar:
                self.add_member(tar,'Runner.app',tarfile.DIRTYPE,mode=0o755)
                info=tarfile.TarInfo('Runner.app/visible');info.pax_headers=headers;info.size=1
                tar.addfile(info,io.BytesIO(b'x'))
            with self.subTest(label=label),self.assertRaises(ValueError):h.archive_tree(archive)
        archive=self.root/'tail.tar';h.write_tar(self.bundle,archive,h.bundle_tree(self.bundle))
        with archive.open('ab') as stream:stream.write(b'X'*512)
        with self.assertRaises(ValueError):h.archive_tree(archive)

    def test_source_escaping_symlink_must_not_be_packed(self):
        import ios_launch_handoff as h
        (self.bundle/'forbidden').symlink_to('../outside')
        with self.assertRaises(ValueError):h.bundle_tree(self.bundle)

    def test_native_signature_and_every_macho_actual_architecture_are_checked(self):
        import ios_launch_handoff as h
        tree=h.bundle_tree(self.bundle)
        calls=[]
        def run(command,**kwargs):
            calls.append(command)
            return subprocess.CompletedProcess(command,0,'','Identifier=eugggeneee.journal\nCDHash='+'a'*40+'\nSignature=adhoc\n')
        with patch.object(h.subprocess,'run',side_effect=run),patch.object(h,'read',return_value='x86_64') as lipo:
            proof=h.native_product(self.bundle,tree)
            self.assertEqual(proof['signing']['cdhash'],'a'*40)
            self.assertEqual(len(proof['macho']),3)
            self.assertEqual(lipo.call_count,3)
            self.assertIn('--verify',calls[0]);self.assertIn('--deep',calls[0]);self.assertIn('--strict',calls[0])
            self.assertIn('-d',calls[1]);self.assertNotIn('--sign',calls[0]+calls[1])
        for output in ('arm64','x86_64evil','', 'x86_64 x86_64'):
            with self.subTest(output=output),patch.object(h.subprocess,'run',side_effect=run), \
                    patch.object(h,'read',return_value=output),self.assertRaises(ValueError):h.native_product(self.bundle,tree)
        with patch.object(h.subprocess,'run',side_effect=subprocess.CalledProcessError(1,['codesign'])),self.assertRaises(subprocess.CalledProcessError):
            h.native_product(self.bundle,tree)
        self.make_file('Frameworks/invalid.dylib',b'not a Mach-O')
        with patch.object(h.subprocess,'run',side_effect=run),patch.object(h,'read',return_value='x86_64'),self.assertRaises(ValueError):
            h.native_product(self.bundle,h.bundle_tree(self.bundle))
        (self.bundle/'Frameworks/invalid.dylib').unlink()
        (self.bundle/'Frameworks/App.framework/flutter_assets/kernel_blob.bin').unlink()
        with self.assertRaises(ValueError):h.native_product(self.bundle,h.bundle_tree(self.bundle))

    def test_artifact_identity_requires_immutable_same_run_recipe_side_and_attempt(self):
        import ios_launch_handoff as h
        raw=b'zip test bytes';sha=hashlib.sha256(raw).hexdigest()
        name=h.artifact_name(self.ctx,'1')
        meta=dict(id=123,name=name,digest='sha256:'+sha,size_in_bytes=len(raw),expired=False,
                  workflow_run=dict(id=33,head_sha=self.ctx['recipe']))
        proof=h.artifact_identity(meta,self.ctx,'123',sha,'1');self.assertEqual(proof['id'],123)
        for change in (dict(id=124),dict(expired=True),dict(name=name.replace('baseline','candidate')),
                       dict(digest='sha256:'+'f'*64),dict(workflow_run=dict(id=34,head_sha=self.ctx['recipe'])),
                       dict(workflow_run=dict(id=33,head_sha='c'*40))):
            with self.subTest(change=change),self.assertRaises(ValueError):h.artifact_identity(meta|change,self.ctx,'123',sha,'1')
        with self.assertRaises(ValueError):h.artifact_identity(meta,self.ctx,'123',sha,'3')

    def test_full_pack_consume_and_retain_roundtrip_with_negative_original_artifacts(self):
        import ios_launch_handoff as h
        import motion_review as m
        app=self.root/'source';app.mkdir()
        for name,data in ((m.LAUNCH,(m.HERE/'motion_review_launch.dart.in').read_bytes()),
                          (m.TARGET,b'exact test'),('integration_test/fixture.dart',b'exact fixture'),
                          ('pubspec.lock',b'actual lock'),('.fvmrc',b'{"flutter":"3.50.3"}')):
            p=app/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(data)
        compiled=app/m.IOS_BUNDLE;compiled.parent.mkdir(parents=True)
        shutil.copytree(self.bundle,compiled,symlinks=True)
        producer_temp=self.root/'producer-temp';build=producer_temp/h.BUILD_DIR;build.mkdir(parents=True)
        (build/h.BUILD_LOG).write_text('fixture build log, not native proof')
        output=self.root/'sealed'
        producer=self.ctx|{'attempt':'1'}
        flutter=dict(frameworkVersion='3.50.3',frameworkRevision='framework',engineRevision='engine',dartSdkVersion='3.14.3')
        native=dict(hostArch='x86_64',hostOS='26.7.3',runnerArch='X64',imageOS='macos26',
                    imageVersion='fixture',xcode='Xcode 26.3\nBuild version 17C529',iosSimulatorSDK='26.2',flutter=flutter)
        def codesign(command,**kwargs):
            return subprocess.CompletedProcess(command,0,'','Identifier=eugggeneee.journal\nCDHash='+'a'*40+'\nSignature=adhoc\n')
        with patch.object(h,'context',return_value=producer),patch.dict(os.environ,RUNNER_TEMP=str(producer_temp)), \
                patch.object(h,'native_toolchain',return_value=native),patch.object(h.subprocess,'check_output',return_value=b'commit lock'), \
                patch.object(h,'read',return_value='x86_64'),patch.object(h.subprocess,'run',side_effect=codesign):
            h.pack(app,output)
        value=json.loads((output/h.RECEIPT).read_text())
        self.assertEqual(value['binarySHA256'],h.digest(compiled/m.IOS_KERNEL))
        self.assertEqual(value['treeSHA256'],h.tree_digest(value['tree']))
        # The consumer starts from a separate clean source (no launch app in its build).
        shutil.rmtree(app/'build')
        for case in ('valid','wrong-zip','wrong-source','wrong-tar','extra-zip','wrong-signature','wrong-sdk','wrong-host','wrong-image-version','wrong-run'):
            with self.subTest(case=case):
                temp=self.root/('consumer-'+case);temp.mkdir()
                orig=self.root/(case+'.zip');supplied=json.loads(json.dumps(value))
                if case=='wrong-source':supplied['source']='c'*40
                if case=='wrong-sdk':supplied['toolchain']['iosSimulatorSDK']='26.4'
                if case=='wrong-host':supplied['toolchain']['hostOS']='15.8.3'
                if case=='wrong-image-version':supplied['toolchain']['imageVersion']='foreign'
                with zipfile.ZipFile(orig,'w') as z:
                    z.writestr(h.RECEIPT,json.dumps(supplied))
                    z.write(output/h.BUILD_LOG,h.BUILD_LOG)
                    if case=='wrong-tar':z.writestr(h.ARCHIVE,(output/h.ARCHIVE).read_bytes()+b'changed')
                    else:z.write(output/h.ARCHIVE,h.ARCHIVE)
                    if case=='extra-zip':z.writestr('foreign','bad')
                sha=h.digest(orig);meta=dict(id=123,name=h.artifact_name(self.ctx,'1'),digest='sha256:'+sha,
                    size_in_bytes=orig.stat().st_size,expired=False,workflow_run=dict(id=34 if case=='wrong-run' else 33,head_sha=self.ctx['recipe']))
                def native_read(*args,**kwargs):
                    if args[:2]==('gh','api'):return json.dumps(meta)
                    if args[:3]==('xcrun','lipo','-archs'):return 'x86_64'
                    self.fail(repr(args))
                def run(command,**kwargs):
                    if command[:2]==['gh','api']:
                        data=orig.read_bytes();kwargs['stdout'].write(data if case!='wrong-zip' else data+b'x')
                        return subprocess.CompletedProcess(command,0)
                    if case=='wrong-signature':raise subprocess.CalledProcessError(1,command)
                    return codesign(command,**kwargs)
                with patch.object(h,'context',return_value=self.ctx),patch.dict(os.environ,RUNNER_TEMP=str(temp)), \
                        patch.object(h,'native_toolchain',return_value=native),patch.object(h.subprocess,'check_output',return_value=b'commit lock'), \
                        patch.object(h,'read',side_effect=native_read),patch.object(h.subprocess,'run',side_effect=run):
                    if case!='valid':
                        with self.assertRaises((ValueError,subprocess.CalledProcessError)):h.consume(app,'123',sha,'1')
                        self.assertFalse((temp/h.HANDOFF).exists());continue
                    h.consume(app,'123',sha,'1')
                    admitted=temp/h.CONSUMER_DIR/h.BUNDLE
                    self.assertFalse(admitted.is_relative_to(app));self.assertFalse((app/m.IOS_BUNDLE).exists())
                    self.assertEqual(h.bundle_tree(admitted),value['tree'])
                    self.assertFalse((temp/h.CONSUMER_DIR/'artifact.zip').exists())
                    self.assertFalse((temp/h.CONSUMER_DIR/h.ARCHIVE).exists())
                    evidence=self.root/'motion-evidence';evidence.mkdir()
                    bundle,handoff=h.retain(app,evidence);self.assertEqual(bundle,admitted)
                    self.assertEqual(handoff['artifact']['sha256'],sha)
                    report=dict(source=self.ctx['source'],recipe=self.ctx['recipe'],changed=False,run='33',attempt='2',
                                testSHA256=value['testSHA256'],fixtureSHA256=value['fixtureSHA256'],
                                lockSHA256=value['lockSHA256'],toolchain=flutter,
                                device=dict(launchHandoffSHA256=h.digest(evidence/'launch-handoff.json')),
                                launch=dict(command=m.IOS_BUILD,observerSHA256=value['observerSHA256'],binarySHA256=value['binarySHA256']))
                    h.verify(evidence,report)
                    saved=(evidence/'launch-handoff.json').read_bytes()
                    for field in ('source','recipe','binarySHA256','fixtureSHA256','lockSHA256'):
                        wrong=json.loads(saved);wrong['manifest'][field]='c'*64
                        (evidence/'launch-handoff.json').write_text(json.dumps(wrong))
                        report['device']['launchHandoffSHA256']=h.digest(evidence/'launch-handoff.json')
                        with self.assertRaises(ValueError):h.verify(evidence,report)
                    wrong=json.loads(saved);wrong['manifest']['toolchain']['hostOS']='15.8.3'
                    (evidence/'launch-handoff.json').write_text(json.dumps(wrong))
                    report['device']['launchHandoffSHA256']=h.digest(evidence/'launch-handoff.json')
                    with self.assertRaises(ValueError):h.verify(evidence,report)
                    (evidence/'launch-handoff.json').write_bytes(saved)
                    (admitted/'Runner').chmod(0o644)
                    with self.assertRaises(ValueError):h.retain(app,evidence)

    def test_native_toolchain_fails_closed_for_actual_architecture_version_or_sdk(self):
        import ios_launch_handoff as h
        correct={('uname','-m'):'x86_64',('sw_vers','-productVersion'):'26.7.3',
                 ('xcodebuild','-version'):'Xcode 26.3\nBuild version 17C529',
                 ('xcrun','--sdk','iphonesimulator','--show-sdk-version'):'26.2'}
        for change in ({}, {('uname','-m'):'arm64'},{('sw_vers','-productVersion'):'15.8.3'},
                       {('xcodebuild','-version'):'Xcode 26.3\nBuild version foreign'},
                       {('xcrun','--sdk','iphonesimulator','--show-sdk-version'):'26.3'}):
            with self.subTest(change=change),patch.dict(os.environ,RUNNER_ARCH='X64'), \
                    patch.object(h,'read',side_effect=lambda *a,**k:(correct|change)[a]), \
                    patch.object(h,'flutter_toolchain',return_value={'frameworkVersion':'fixture'}):
                if change:
                    with self.assertRaises(ValueError):h.native_toolchain(self.root)
                else:self.assertEqual(h.native_toolchain(self.root)['iosSimulatorSDK'],'26.2')

    def test_workflow_same_run_producers_native_capture_never_rebuilds_launch(self):
        flow=(ROOT/'.github/workflows/motion-review.yml').read_text()
        producer=(ROOT/'.github/workflows/ios-motion-launch.yml').read_text()
        self.assertIn('ios_launch_baseline',flow);self.assertIn('ios_launch_candidate',flow)
        self.assertIn('needs.ios_launch_baseline.outputs.artifact_id',flow)
        self.assertIn('needs.ios_launch_candidate.outputs.artifact_digest',flow)
        self.assertIn('runs-on: macos-26-intel',producer)
        self.assertIn('Build version 17C529',producer);self.assertIn('iphonesimulator --show-sdk-version',producer)
        self.assertIn('motion_review.py build-ios-launch --app capture-app',producer)
        self.assertNotIn('motion_review.py build-ios-launch --app capture-app',flow)
        self.assertLess(flow.index('ios_launch_handoff.py consume'),flow.index('motion_review.py record --app capture-app'))
        self.assertIn('queue: max',producer);self.assertNotIn('actions: write',producer)
        self.assertNotIn('simctl boot',producer);self.assertNotIn('codesign --sign',producer)
        self.assertNotIn('android_app.py prepare',producer)


if __name__=='__main__':unittest.main()
