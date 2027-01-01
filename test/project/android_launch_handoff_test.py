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
        self.assertIn("'scripts/video/AndroidLaunchSigner.java'",flow)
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

    @staticmethod
    def signer_output(prefix='V3.0 Signer:',v2=True,v3=True,subject='CN=Android Debug, O=Android, C=US'):
        # Real Build Tools37 shape, with only test fingerprints substituted.
        lines=['Verifies',
               'Verified using v1 scheme (JAR signing): true',
               f'Verified using v2 scheme (APK Signature Scheme v2): {str(v2).lower()}',
               f'Verified using v3 scheme (APK Signature Scheme v3): {str(v3).lower()}',
               'Verified using v3.1 scheme (APK Signature Scheme v3.1): false',
               'Verified using v3.2 scheme (APK Signature Scheme v3.2): false',
               'Verified using v4 scheme (APK Signature Scheme v4): false',
               'Verified for SourceStamp: false',
               'Number of signers: 1',
               prefix+' certificate DN: '+subject,
               prefix+' certificate SHA-256 digest: '+'a'*64,
               prefix+' certificate SHA-1 digest: '+'b'*40,
               prefix+' certificate MD5 digest: '+'c'*32,
               prefix+' key algorithm: RSA',
               prefix+' key size (bits): 2048',
               prefix+' public key SHA-256 digest: '+'d'*64]
        return '\n'.join(lines)

    def test_pinned_apksigner37_real_prefixes_and_legacy(self):
        import android_launch_handoff as h
        for prefix,v2,v3,scheme in [('V3.0 Signer:',True,True,'V3.0'),
                                   ('V2 Signer:',True,False,'V2'),
                                   ('V1 Signer:',False,False,'V1'),
                                   ('Signer #1',True,True,'V3.0')]:
            with self.subTest(prefix=prefix):
                self.assertEqual(h.verified_debug_certificate(
                    self.signer_output(prefix,v2,v3)),('a'*64,scheme,'CN=Android Debug,O=Android,C=US'))

    def test_actual_agp_9_3_1_and_keytool_debug_subject_orders_only(self):
        import android_launch_handoff as h
        # Direct AGP sdk-common32.3.1 createDebugStore + SDK37 produces the
        # reverse order, whereas ordinary JDK keytool produces the original.
        for subject in ('CN=Android Debug, O=Android, C=US','C=US, O=Android, CN=Android Debug',
                        'CN=Android Debug,O=Android,C=US','C=US,O=Android,CN=Android Debug'):
            with self.subTest(subject=subject):
                self.assertEqual(h.verified_debug_certificate(self.signer_output(subject=subject)),
                                 ('a'*64,'V3.0',subject.replace(', ',',')))
        for subject in ('C=CA, O=Android, CN=Android Debug','C=US, O=Andrоid, CN=Android Debug',
                        'C=US, O=Android, CN=android debug','C=US, O=android, CN=Android Debug',
                        'O=Android, C=US, CN=Android Debug','CN=Android Debug, C=US, O=Android',
                        'C=US, O=Android, CN=Android Debug, OU=extra',
                        'C=US, O=Android, CN=Android Debug, CN=Android Debug',
                        'C=US+O=Android, CN=Android Debug',
                        'C=US, O=Android, CN=Android Debug+OU=extra',
                        'C=US, O=Android, CN=Android Debug\\, OU=extra',
                        'C=US, O=Android, CN=Android Debug ', 'C=US, O=Android',
                        'C=US, O=Android, CN=Android Debug\nC=US'):
            with self.subTest(subject=subject),self.assertRaises(ValueError):
                h.verified_debug_certificate(self.signer_output(subject=subject))

    def test_reject_rotation_multiple_malformed_or_non_debug_certificate(self):
        import android_launch_handoff as h
        good=self.signer_output()
        mutations=[
            good.replace('Number of signers: 1','Number of signers: 2'),
            good.replace('Number of signers: 1','Number of signers: 1\nNumber of signers: 1'),
            good.replace('Number of signers: 1',''),
            good.replace('Verifies','DOES NOT VERIFY'),
            good.replace('V3.0 Signer:', 'V3.1 Signer:'),
            good.replace('V3.0 Signer:', 'V3.2 Signer:'),
            good.replace('V3.0 Signer:', 'Foreign Signer:'),
            good.replace('V3.0 Signer:', 'Signer #2'),
            good.replace('V3.0 Signer:', 'V2 Signer:'),
            good.replace('scheme (APK Signature Scheme v3.1): false','scheme (APK Signature Scheme v3.1): true'),
            good.replace('scheme (APK Signature Scheme v3.2): false','scheme (APK Signature Scheme v3.2): true'),
            good.replace('Verified for SourceStamp: false','Verified for SourceStamp: true'),
            good.replace('CN=Android Debug, O=Android, C=US','CN=Foreign, O=Android, C=US'),
            good+'\nV3.0 Signer: certificate SHA-256 digest: '+'a'*64,
            good+'\nSigner #2 certificate SHA-256 digest: '+'b'*64,
            good+'\nSource Stamp Signer certificate SHA-256 digest: '+'b'*64,
            good.replace('certificate SHA-256 digest: '+'a'*64,'certificate SHA-256 digest: malformed'),
            good.replace('certificate SHA-256 digest: '+'a'*64,'public key SHA-256 digest: '+'a'*64),
            good+'\nV3.0 Signer: certificate DN: CN=Foreign',
            good.replace('scheme (APK Signature Scheme v3.2): false','scheme (APK Signature Scheme v3.2): unknown'),
        ]
        for i,output in enumerate(mutations):
            with self.subTest(i=i),self.assertRaises(ValueError):
                h.verified_debug_certificate(output)

    def test_signature_tools_exact_package_and_verified_single_certificate(self):
        import android_launch_handoff as h
        with tempfile.TemporaryDirectory() as tmp,patch.object(h,'APKSIG_SHA256',hashlib.sha256(b'unit jar').hexdigest()):
            root=Path(tmp)
            for version in ('36.0.0','37.0.0','38.0.0'):
                tools=root/'build-tools'/version;tools.mkdir(parents=True)
                for name in ('apksigner','aapt'):
                    path=tools/name
                    path.write_text('#!/bin/bash\nexit 0\n')
                    path.chmod(0o700)
                (tools/'lib').mkdir()
                (tools/'lib/apksigner.jar').write_bytes(b'unit jar')
                (tools/'source.properties').write_text('Pkg.Revision='+version+'\n')
            java=root/'java/bin/java'
            java.parent.mkdir(parents=True)
            java.write_text('#!/bin/bash\nexit 0\n')
            java.chmod(0o700)
            env={'ANDROID_HOME':str(root),'JAVA_HOME':str(java.parent.parent)}
            # Exact SDK 37.0.0 verbose shape, independently observed with
            # a signed disposable APK. The public-key digest is not a cert.
            signer=self.signer_output()
            subject='CN=Android Debug,O=Android,C=US'
            api_proof='a'*64+'\n'+subject
            badging="package: name='eugggeneee.journal' versionCode='1'\napplication-debuggable"
            with patch.dict(h.os.environ,env),patch.object(h,'read',side_effect=[signer,api_proof,badging]) as read:
                proof=h.signing(root/'app.apk')
                self.assertEqual(proof['certificateSHA256'],'a'*64)
                self.assertTrue(proof['lineageAbsent'])
                self.assertEqual(proof['certificateSubject'],subject)
                self.assertEqual(proof['apksigSHA256'],h.APKSIG_SHA256)
                self.assertTrue(read.call_args_list[0].args[0].endswith('/37.0.0/apksigner'))
                self.assertEqual(read.call_args_list[0].args[1:4],('verify','--verbose','--print-certs'))
                self.assertEqual(read.call_args_list[1].args,(
                    str(java),'--class-path',str(root/'build-tools/37.0.0/lib/apksigner.jar'),
                    '--source','17',str(ROOT/'scripts/video/AndroidLaunchSigner.java'),str(root/'app.apk')))
            for output,package in (('no verified signer',badging),(signer,"package: name='foreign'"),
                                   (signer+'\nSigner #2 certificate SHA-256 digest: '+'b'*64,badging),
                                   (signer,badging.replace('application-debuggable','')),
                                   (signer,badging+'\napplication-debuggable')):
                with self.subTest(output=output,package=package),patch.dict(h.os.environ,env), \
                     patch.object(h,'read',side_effect=[output,api_proof,package]),self.assertRaises(ValueError):
                    h.signing(root/'app.apk')
            with patch.dict(h.os.environ,env), \
                 patch.object(h,'read',side_effect=subprocess.CalledProcessError(1,['apksigner'])), \
                 self.assertRaises(subprocess.CalledProcessError):
                h.signing(root/'app.apk')
            # A valid CLI result alone is insufficient: genuine V3.0 rotation
            # returns one current cert. Java's structured lineage gate must
            # succeed and match the exact DER fingerprint before badging.
            for api in ('b'*64+'\n'+subject,'unknown','a'*64,
                        'a'*64+'\nC=US,O=Android,CN=Android Debug',
                        'a'*64+'\nCN=Android Debug,O=Android,C=US\nextra',
                        subprocess.CalledProcessError(1,['java'])):
                with self.subTest(api=api),patch.dict(h.os.environ,env), \
                     patch.object(h,'read',side_effect=[signer,api,badging]) as read, \
                     self.assertRaises((ValueError,subprocess.CalledProcessError)):
                    h.signing(root/'app.apk')
                self.assertEqual(read.call_count,2)
            agp_subject='C=US,O=Android,CN=Android Debug'
            with patch.dict(h.os.environ,env),patch.object(h,'read',side_effect=[
                self.signer_output(subject='C=US, O=Android, CN=Android Debug'),
                'a'*64+'\n'+agp_subject,badging]):
                self.assertEqual(h.signing(root/'app.apk')['certificateSubject'],agp_subject)
            pinned=root/'build-tools/37.0.0'
            (pinned/'source.properties').write_text('Pkg.Revision=38.0.0\n')
            with patch.dict(h.os.environ,env),patch.object(h,'read') as read, \
                 self.assertRaisesRegex(ValueError,'Missing or changed pinned official SDK37'):
                h.signing(root/'app.apk')
            read.assert_not_called()
            (pinned/'source.properties').write_text('Pkg.Revision=37.0.0\n')
            for jar in (b'changed jar',None):
                if jar is None:
                    (pinned/'lib/apksigner.jar').unlink()
                else:
                    (pinned/'lib/apksigner.jar').write_bytes(jar)
                with patch.dict(h.os.environ,env),patch.object(h,'read') as read, \
                     self.assertRaisesRegex(ValueError,'Missing or changed pinned official SDK37'):
                    h.signing(root/'app.apk')
                read.assert_not_called()
            (pinned/'lib/apksigner.jar').write_bytes(b'unit jar')
            java.unlink()
            with patch.dict(h.os.environ,env),patch.object(h,'read',return_value=signer) as read, \
                 self.assertRaisesRegex(ValueError,'Missing installed JDK'):
                h.signing(root/'app.apk')
            self.assertEqual(read.call_count,1)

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
