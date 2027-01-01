"""Producer/consumer Android launch proof contracts; no native pass fixture."""
from pathlib import Path
import hashlib
import json
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/video'))


class AndroidLaunchHandoffTest(unittest.TestCase):
    def test_split_jobs_have_unique_immutable_outputs_and_preserve_recipe(self):
        flow=(ROOT/'.github/workflows/motion-review.yml').read_text()
        producer=ROOT/'.github/workflows/android-motion-launch.yml'
        self.assertTrue(producer.is_file())
        self.assertIn('needs: [merged_identity, android_launch_baseline, android_launch_candidate, ios_launch_baseline, ios_launch_candidate]',flow)
        self.assertIn('needs.android_launch_baseline.outputs.artifact_id',flow)
        self.assertIn('needs.android_launch_candidate.outputs.artifact_id',flow)
        self.assertIn('actions: read',flow)
        self.assertNotIn('actions: write',flow)
        self.assertNotIn('motion_review.py build-launch --app capture-app',flow)
        self.assertIn('motion_review.py build-launch --app capture-app',producer.read_text())
        self.assertLess(flow.index('android_launch_handoff.py consume'),flow.index('uses: reactivecircus/android-emulator-runner'))
        for retained in ('target: google_apis_playstore',"system-image-api-level: '36.1'",'cores: 3','ram-size: 4096M',
                         '-gpu swiftshader_indirect -no-snapshot','disable-animations: false'):
            self.assertIn(retained,flow)

    def test_archive_metadata_digest_exact_producer_run_side_and_attempt(self):
        import android_launch_handoff as h
        recipe='a'*40
        context=dict(source='b'*40,recipe=recipe,side='baseline',run='33',attempt='2')
        producer=h.artifact_name(context,'1')
        raw=b'zip bytes';digest=hashlib.sha256(raw).hexdigest()
        meta=dict(id=123,name=producer,digest='sha256:'+digest,size_in_bytes=len(raw),expired=False,
                  workflow_run=dict(id=33,head_sha=recipe))
        expected=h.artifact_identity(meta,context,'123',digest,'1')
        self.assertEqual(expected['id'],123)
        self.assertEqual(expected['sha256'],digest)
        for change in (dict(id=124),dict(expired=True),dict(name=producer+'-wrong'),
                       dict(digest='sha256:'+'f'*64),dict(workflow_run=dict(id=34,head_sha=recipe)),
                       dict(workflow_run=dict(id=33,head_sha='c'*40))):
            with self.subTest(change=change),self.assertRaises(ValueError):
                h.artifact_identity(meta|change,context,'123',digest,'1')
        with self.assertRaises(ValueError):h.artifact_identity(meta,context,'123',digest,'3')

    def test_strict_apk_elf_x86_64_and_archive_entries(self):
        import android_launch_handoff as h
        with tempfile.TemporaryDirectory() as tmp:
            apk=Path(tmp)/'app-debug.apk'
            def make(arch='x86_64',machine=62,extra=None):
                header=b'\x7fELF'+bytes([2,1,1])+b'\0'*11+struct.pack('<H',machine)+b'\0'*30
                with zipfile.ZipFile(apk,'w') as z:
                    z.writestr(f'lib/{arch}/libflutter.so',header)
                    z.writestr('assets/flutter_assets/kernel_blob.bin',b'kernel')
                    if extra:z.writestr(*extra)
            make()
            self.assertEqual(h.apk_abis(apk),['x86_64'])
            for a,m in (('x86_64',183),('arm64-v8a',183)):
                make(a,m)
                with self.assertRaises(ValueError):h.apk_abis(apk)
            make(extra=('../escape',b'bad'))
            with self.assertRaises(ValueError):h.apk_abis(apk)
            outer=Path(tmp)/'handoff.zip'
            with zipfile.ZipFile(outer,'w') as z:
                z.writestr('app-debug.apk',b'unit')
                z.writestr('receipt.json',b'{}')
            with zipfile.ZipFile(outer) as z:
                h.safe_entries(z,{'app-debug.apk','receipt.json'})
            with zipfile.ZipFile(outer,'a') as z:z.writestr('foreign',b'bad')
            with zipfile.ZipFile(outer) as z:
                with self.assertRaises(ValueError):h.safe_entries(z,{'app-debug.apk','receipt.json'})

    def test_consume_exact_original_zip_and_independent_manifest_or_no_materialization(self):
        import android_launch_handoff as h
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            app=root/'app'
            app.mkdir()
            ctx=dict(source='b'*40,recipe='a'*40,side='baseline',run='33',attempt='2')
            apk=b'authentic unit APK payload'
            value=dict(command=['flutter'],observerSHA256='c'*64,source=ctx['source'],
                       recipe=ctx['recipe'],binarySHA256=hashlib.sha256(apk).hexdigest(),
                       sourceLockSHA256='d'*64,toolchain={'frameworkRevision':'e'*40},
                       signing={'certificateSHA256':'f'*64})
            outer=root/'input.zip'
            def pack(manifest):
                with zipfile.ZipFile(outer,'w') as z:
                    z.writestr('app-debug.apk',apk)
                    z.writestr('receipt.json',json.dumps(manifest))
                raw=outer.read_bytes()
                sha=hashlib.sha256(raw).hexdigest()
                return raw,sha,dict(id=123,name=h.artifact_name(ctx,'1'),digest='sha256:'+sha,
                                     size_in_bytes=len(raw),expired=False,
                                     workflow_run=dict(id=33,head_sha=ctx['recipe']))
            def consume(name,manifest,mutate=None):
                temp=root/name;temp.mkdir()
                raw,sha,meta=pack(manifest)
                def download(argv,stdout,**kwargs):stdout.write(raw if not mutate else mutate(raw))
                def computed(a,p,c,attempt):
                    self.assertEqual((a,c,attempt),(app,ctx,'1'))
                    self.assertEqual(p.read_bytes(),apk)
                    return value
                with patch.dict(h.os.environ,{'RUNNER_TEMP':str(temp)}),patch.object(h,'context',return_value=ctx), \
                     patch.object(h,'read',return_value=json.dumps(meta)),patch.object(h,'manifest',side_effect=computed), \
                     patch.object(h.subprocess,'run',side_effect=download):
                    h.consume(app,'123',sha,'1')
                return temp
            failures=[('bad-observer',value|{'observerSHA256':'1'*64},None),
                      ('bad-sdk',value|{'toolchain':{}},None),
                      ('bad-lock',value|{'sourceLockSHA256':'0'*64},None),
                      ('bad-signer',value|{'signing':{}},None),
                      ('bad-apk',value|{'binarySHA256':'0'*64},None),
                      ('bad-original-zip',value,lambda raw:raw[:-1]+b'X')]
            for name,manifest,mutate in failures:
                with self.subTest(name=name),self.assertRaises(ValueError):
                    consume(name,manifest,mutate)
                self.assertFalse((app/h.APK).exists())
                self.assertFalse((root/name/h.HANDOFF).exists())
            temp=consume('verified',value)
            self.assertEqual((app/h.APK).read_bytes(),apk)
            self.assertEqual(json.loads((temp/h.LAUNCH_RECEIPT).read_text()),h.launch_receipt(value))
            self.assertEqual(json.loads((temp/h.HANDOFF).read_text())['consumerAttempt'],'2')
            with self.assertRaisesRegex(ValueError,'stale'):
                consume('stale-materialization',value)

    def test_signature_tools_exact_package_and_verified_single_certificate(self):
        import android_launch_handoff as h
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            for version in ('36.0.0','37.0.0','38.0.0'):
                tools=root/'build-tools'/version;tools.mkdir(parents=True)
                for name in ('apksigner','aapt'):
                    path=tools/name
                    path.write_text('#!/bin/bash\nexit 0\n')
                    path.chmod(0o700)
            signer='Signer #1 certificate SHA-256 digest: '+'a'*64
            badging="package: name='eugggeneee.journal' versionCode='1'"
            with patch.dict(h.os.environ,{'ANDROID_HOME':str(root)}),patch.object(h,'read',side_effect=[signer,badging]) as read:
                self.assertEqual(h.signing(root/'app.apk')['certificateSHA256'],'a'*64)
                self.assertTrue(read.call_args_list[0].args[0].endswith('/37.0.0/apksigner'))
            for output,package in (('no verified signer',badging),(signer,"package: name='foreign'"),
                                   (signer+'\nSigner #2 certificate SHA-256 digest: '+'b'*64,badging)):
                with self.subTest(output=output,package=package),patch.dict(h.os.environ,{'ANDROID_HOME':str(root)}), \
                     patch.object(h,'read',side_effect=[output,package]),self.assertRaises(ValueError):
                    h.signing(root/'app.apk')
            with patch.dict(h.os.environ,{'ANDROID_HOME':str(root)}), \
                 patch.object(h,'read',side_effect=subprocess.CalledProcessError(1,['apksigner'])), \
                 self.assertRaises(subprocess.CalledProcessError):
                h.signing(root/'app.apk')

    def test_uninstall_only_exact_installed_launch_after_both_lifecycle_checks(self):
        import android_launch_handoff as h
        adb=['adb','-s','emulator-5554']
        sha='a'*64
        path='/data/app/~~token/eugggeneee.journal-token/base.apk'
        launch=dict(binarySHA256=sha,measured={'cold':{'pid':11}},recorded={'cold':{'pid':22}})
        commands=[]
        def read(*args,timeout=30):
            commands.append(args)
            if args[-3:]==('pm','path','eugggeneee.journal'):return 'package:'+path
            if args[-2:]==('sha256sum',path):return sha+' '+path
            if args[-2:]==('uninstall','eugggeneee.journal'):return 'Success'
            if args[-3:]==('list','packages','eugggeneee.journal'):return ''
            raise AssertionError(args)
        with patch.object(h.subprocess,'run',return_value=subprocess.CompletedProcess([],1,'','')):
            receipt=h.retire(adb,launch,sha,read=read,lifecycle=lambda value,ios:None)
        self.assertEqual(receipt['installedSHA256'],sha)
        self.assertTrue(receipt['packageAbsent'])
        self.assertEqual(commands.count((*adb,'uninstall','eugggeneee.journal')),1)
        commands.clear()
        with self.assertRaises(ValueError):
            h.retire(adb,launch,'b'*64,read=read,lifecycle=lambda value,ios:None)
        self.assertFalse(any('uninstall' in c for c in commands))
        commands.clear()
        with self.assertRaises(ValueError):
            h.retire(adb,launch,sha,read=read,lifecycle=lambda value,ios:(_ for _ in ()).throw(ValueError('no lifecycle')))
        self.assertFalse(commands)
