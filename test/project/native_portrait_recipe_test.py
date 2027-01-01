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
import portrait_ready as readiness
import video_manifest as verify
from android_anr import FILES, evidence
import native_video_test


LAUNCHER='com.google.android.apps.nexuslauncher'


def healthy(*args,pid='572'):
    if args==('getprop','sys.boot_completed'):return '1'
    if args==('pidof','system_server'):return pid
    if args[:2]==('service','check'):return f'Service {args[2]}: found'
    if args==('dumpsys','window','displays'):return f'mCurrentFocus=Window{{abc u0 {LAUNCHER}/.NexusLauncherActivity}}'
    if args==('dumpsys','activity','activities'):return f'topResumedActivity=ActivityRecord{{abc u0 {LAUNCHER}/.NexusLauncherActivity}}'
    if args==('pm','list','packages','eugggeneee.journal'):return ''
    if args==('logcat','-b','events','-d','-s','am_anr'):return '--------- beginning of events'
    raise AssertionError(args)


class ServiceAdmissionTests(unittest.TestCase):
    def run_window(self,read_factory):
        with tempfile.TemporaryDirectory() as t:
            path=Path(t)/readiness.RECEIPT;clock=[0.0]
            def sleep(n):clock[0]+=n
            read=read_factory(clock)
            report=readiness.wait(read,path,now=lambda:clock[0],sleep=sleep)
            sleep(24)
            readiness.confirm(read,path,report,now=lambda:clock[0])
            return json.loads(path.read_text())

    def test_exact_21s_same_pid_and_reject_transient_pm224(self):
        def factory(clock):
            def read(*a):
                if clock[0]==9 and a[:3]==('pm','list','packages'):
                    raise subprocess.CalledProcessError(224,'pm',stderr='Broken pipe')
                return healthy(*a,pid='572' if clock[0]<18 else '573')
            return read
        proof=self.run_window(factory);samples=proof['samples'];stable=samples[proof['first']:proof['last']+1]
        self.assertEqual(stable[0]['at'],18);self.assertEqual(stable[-1]['at'],39)
        self.assertTrue(any(s.get('returncode')==224 and not s['healthy'] for s in samples))
        readiness.validate(proof)
        for broken in ('pid','packages','window','gap'):
            p=copy.deepcopy(proof);sample=p['samples'][p['last']]
            if broken=='pid':sample['pid']='other'
            if broken=='packages':sample['checks']['packages']='package:eugggeneee.journal'
            if broken=='window':sample['checks']['window']='mCurrentFocus=unknown'
            if broken=='gap':sample['at']+=30
            with self.subTest(broken=broken),self.assertRaises(ValueError):readiness.validate(p)

    def test_missing_window_binder_resets_and_never_waives(self):
        def factory(clock):
            def read(*a):
                if clock[0]<30 and a==('service','check','window'):return 'Service window: not found'
                return healthy(*a)
            return read
        proof=self.run_window(factory);self.assertEqual(proof['samples'][proof['first']]['at'],30)
        self.assertEqual(proof['samples'][proof['last']]['at'],51)
        self.assertTrue(all(not s['healthy'] for s in proof['samples'][:proof['first']]))

    def test_any_anr_fatal_and_framework_replacement_after_original_gate_fails(self):
        with tempfile.TemporaryDirectory() as t:
            path=Path(t)/readiness.RECEIPT;clock=[0.0]
            def sleep(n):clock[0]+=n
            def anr(*a):return 'I am_anr : [0,123,example]' if a[0]=='logcat' and clock[0]>=6 else healthy(*a)
            with self.assertRaises(readiness.UnsafeGuest):readiness.wait(anr,path,now=lambda:clock[0],sleep=sleep)
            self.assertTrue(json.loads(path.read_text())['samples'][-1]['fatal'])
            def absent_anr(*a):
                if a[0]=='logcat':raise subprocess.CalledProcessError(1,'logcat',stderr='offline')
                return healthy(*a)
            with self.assertRaises(readiness.UnsafeGuest):readiness.wait(absent_anr,path,now=lambda:clock[0],sleep=sleep)
            self.assertTrue(json.loads(path.read_text())['samples'][-1]['fatal'])
            observed=readiness.wait(healthy,path,now=lambda:clock[0],sleep=sleep);sleep(24)
            with self.assertRaises(readiness.UnsafeGuest):readiness.confirm(lambda *a:healthy(*a,pid='999'),path,observed,now=lambda:clock[0])
            self.assertEqual(json.loads(path.read_text())['status'],'changed-after-original-gate')

    def test_bounded_timeout_and_never_treat_wrong_pm_output_as_empty(self):
        with tempfile.TemporaryDirectory() as t:
            path=Path(t)/readiness.RECEIPT;clock=[0.0]
            def sleep(n):clock[0]+=n
            def broken(*a):return "cmd: Can't find service: package" if a[:3]==('pm','list','packages') else healthy(*a)
            with self.assertRaises(TimeoutError):readiness.wait(broken,path,now=lambda:clock[0],sleep=sleep)
            self.assertEqual(clock[0],readiness.DEADLINE_SECONDS)
            proof=json.loads(path.read_text());self.assertEqual(proof['status'],'timeout');self.assertTrue(all(not s['healthy'] for s in proof['samples']))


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
            (source/readiness.RECEIPT).write_text('{"status":"timeout"}')
            (source/readiness.STARTUP_LOG).write_bytes(b'actual native diagnostic fixture')
            for f in FILES:(source/f).write_text('--------- beginning of events\n')
            probe={'format':{'duration':'4.1'},'frames':[{'pts_time':pt,'best_effort_timestamp_time':pt} for pt in ('0.00','0.10','3.90')]}
            with patch.object(portrait.subprocess,'check_output',return_value=json.dumps(probe)):
                portrait.preserve_failure(source,target,self.identity())
            self.assertFalse((target/'manifest.json').exists())
            self.assertEqual((target/readiness.STARTUP_LOG).read_bytes(),(source/readiness.STARTUP_LOG).read_bytes())
            self.assertEqual((target/readiness.RECEIPT).read_bytes(),(source/readiness.RECEIPT).read_bytes())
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
            clock=[0.0]
            def advance(n):clock[0]+=n
            observed=readiness.wait(healthy,root/readiness.RECEIPT,now=lambda:clock[0],sleep=advance)
            advance(24)
            proof['device']['portraitReadinessSHA256']=readiness.confirm(healthy,root/readiness.RECEIPT,observed,now=lambda:clock[0])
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
