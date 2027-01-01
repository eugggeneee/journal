"""Recipe-only guards; fixture/mocks are not a real native run."""
import ast
import copy
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/video'))
import native
import portrait_video as portrait
import video_manifest as verify
from android_anr import FILES, evidence
import native_video_test


class PortraitRecipeTests(unittest.TestCase):
    def identity(self):
        body={'sha':portrait.SOURCE,'recipe':'b'*40,'tag':portrait.TAG,'channel':'beta',
              'platform':'android','profile':'phone-portrait','theme':'light','runner':'ubuntu-24.04',
              'release_id':506789671,'schema':'journal-native-video-v1','capturePolicy':portrait.POLICY,
              'assets':{f'Journal-{portrait.TAG}-android.apk':'sha256:'+'1'*64,
                        f'Journal-{portrait.TAG}-ios.ipa':'sha256:'+'2'*64}}
        return self.seal(body)

    @staticmethod
    def seal(body):
        b={k:v for k,v in body.items() if k!='key'}
        return {**b,'key':hashlib.sha256(json.dumps(b,sort_keys=True).encode()).hexdigest()}

    def test_exact_explicit_source_and_new_recipe_required(self):
        ident=self.identity();verify.validate_identity(ident,ident['key']);self.assertTrue(portrait.hardened(ident))
        for field,value in [('runner','ubuntu-latest'),('runner','ubuntu-26.04'),('capturePolicy',None),('recipe',portrait.SOURCE),('sha','a'*40),('tag','v1.1.1-beta.27'),('profile','phone-landscape'),('platform','ios')]:
            b=self.seal({**ident,field:value})
            with self.subTest(field=field),self.assertRaises(ValueError):verify.validate_identity(b,b['key'])
        meta={k:ident[k] for k in ('sha','tag','channel','release_id','assets')}
        with patch.object(native,'identify',return_value=meta), patch.object(native,'latest',return_value=portrait.TAG):
            p=native.plan('beta',portrait.TAG,portrait.SOURCE,'b'*40,'android','light','macos-15','phone-portrait')
            self.assertEqual(p,ident)
            for tag,sha in (('', ''),(portrait.TAG,'')):
                with self.assertRaises(ValueError):native.plan('beta',tag,sha,'b'*40,'android','light','macos-15','phone-portrait')
            old=native.plan('beta',portrait.TAG,portrait.SOURCE,portrait.SOURCE,'android','light','macos-15','phone-portrait')
            self.assertFalse(portrait.hardened(old))
            self.assertEqual(old['runner'],'ubuntu-latest')
            wide=native.plan('beta',portrait.TAG,portrait.SOURCE,'b'*40,'android','dark','macos-15','phone-landscape')
            self.assertFalse(portrait.hardened(wide));self.assertEqual(wide['runner'],'ubuntu-latest')
            ios=native.plan('beta',portrait.TAG,portrait.SOURCE,'b'*40,'ios','light','macos-26-intel','phone-portrait')
            self.assertFalse(portrait.hardened(ios));self.assertEqual(ios['runner'],'macos-26-intel')
            self.assertEqual(p['runner'],'ubuntu-24.04')

    def test_exact_tag_fixture_and_strict_pts_unchanged(self):
        old=subprocess.check_output(['git','-C',str(ROOT),'show',portrait.SOURCE+':scripts/video/native.py'],text=True)
        now=(ROOT/'scripts/video/native.py').read_text()
        for name in ('video_binding','instrument','instrument_landscape','check_timeline','probe'):
            def function(src):return ast.dump(next(n for n in ast.parse(src).body if isinstance(n,ast.FunctionDef) and n.name==name),include_attributes=False)
            self.assertEqual(function(old),function(now),name)
        self.assertEqual(len(native.scenes(ROOT)),portrait.SCENES)
        with self.assertRaisesRegex(ValueError,'excessive timing gap'):native.check_timeline([0,.1,3.2],3.3)

    def test_failed_originals_are_exact_and_never_accepted_as_video(self):
        with tempfile.TemporaryDirectory() as t:
            root=Path(t); source=root/'video'; source.mkdir(); target=root/'diagnostic'
            movie=source/'chapter-001.mp4'; movie.write_bytes(b'unit fixture, not a recording')
            (source/'manifest.json').write_text('must never enter diagnostics')
            (source/'installed.json').write_text('{}')
            for f in FILES:(source/f).write_text('--------- beginning of events\n')
            probe={'format':{'duration':'4.1'},'frames':[{'pts_time':pt,'best_effort_timestamp_time':pt} for pt in ('0.00','0.10','3.90')]}
            with patch.object(portrait.subprocess,'check_output',return_value=json.dumps(probe)):
                portrait.preserve_failure(source,target,self.identity())
            self.assertFalse((target/'manifest.json').exists())
            self.assertEqual((target/movie.name).read_bytes(),movie.read_bytes())
            result=json.loads((target/'UNVERIFIED.json').read_text());self.assertIs(result['verified'],False)
            timing=json.loads((target/(movie.name+'.pts.json')).read_text());self.assertEqual(timing['pts'],['0.00','0.10','3.90'])
            self.assertGreater(timing['ptsSummary']['maxGapSeconds'],2)
            with self.assertRaises(ValueError):verify.verify(target,self.identity()['key'])
            run={'id':73,'status':'completed','conclusion':'success','event':'workflow_dispatch','path':'.github/workflows/native-video.yml','head_sha':'b'*40,'run_attempt':1}
            def get(path):return run if path=='actions/runs/73' else {'total_count':1,'artifacts':[{'id':42,'name':'journal-video-unverified-'+self.identity()['key']+'-a1','expired':False,'digest':'sha256:'+'1'*64}]}
            with self.assertRaises(ValueError):native.reusable(self.identity(),'73',get)

    def test_readback_requires_actual_anr_and_installed_raw_proof(self):
        with tempfile.TemporaryDirectory() as t:
            root=Path(t); _,proof=native_video_test.NativeVideoTest().artifact(root);ident=self.identity();proof['identity']=ident
            expected=[f'light/scene{i}' for i in range(289)]; proof.update(sceneCount=289,expectedScenes=expected)
            proof['chapters'][0]['scenes']=[{'id':n,'wallOffsetSeconds':1} for n in expected]
            proof['device'].update(serial='emulator-5554',guestCores=3,preinstallAdmission='AVD foreground launcher observed for 21.00s without ANR\nJournal absent')
            receipt={'installedSHA256':'a'*64,'builtSHA256':'a'*64,'sourceSHA':ident['sha'],'recipeSHA':ident['recipe'],
                     'fixtureSHA256':proof['fixtureSHA256'],'gradleStoppedBeforeCapture':True,'serial':'emulator-5554'}
            (root/'installed.json').write_text(json.dumps(receipt));proof['installedSHA256']=verify.sha(root/'installed.json')
            for f in FILES:(root/f).write_text('--------- beginning of events\n')
            proof['androidAnrProof']=evidence(root,'emulator-5554')
            (root/'manifest.json').write_text(json.dumps(proof))
            observed={k:proof['chapters'][0][k] for k in ('width','height','durationSeconds','frames','maxInterframeSeconds','sha256','bytes')}
            with patch.object(native,'probe',return_value=observed) as raw:
                verify.verify(root,ident['key'],run='73',attempt='1')
                raw.assert_called_once()
            with patch.object(native,'probe',side_effect=ValueError('Native video contains an excessive timing gap')):
                with self.assertRaises(ValueError):verify.verify(root,ident['key'])
            (root/FILES[1]).write_text('am_anr: actual forbidden fixture')
            with self.assertRaises(ValueError):verify.verify(root,ident['key'])

    def test_workflow_no_new_external_permissions_and_failure_namespace(self):
        w=(ROOT/'.github/workflows/native-video.yml').read_text();self.assertIn('contents: read',w);self.assertNotIn('contents: write',w);self.assertNotIn('actions: write',w)
        self.assertIn('portrait_hardened:',w);self.assertIn('android_host.sh --no-gradle-build',w)
        self.assertIn('runs-on: ${{ needs.plan.outputs.runner }}',w)
        self.assertIn("runs-on: ${{ needs.plan.outputs.portrait_hardened == 'true' && needs.plan.outputs.runner || 'ubuntu-latest' }}",w)
        self.assertIn('android_adb.sh start --host-diagnostics',w);self.assertIn('android_adb.sh probe',w)
        self.assertIn('journal-video-unverified-',w);self.assertIn('if: failure() && needs.plan.outputs.portrait_hardened',w)
        self.assertNotIn('--use-application-binary',w)
