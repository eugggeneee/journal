"""Civil-date recovery recipe and three-run proof regression tests.

Synthetic files and mocked GitHub responses are test-only, never native evidence.
"""
from copy import deepcopy
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import textwrap
import unittest
from unittest.mock import patch
import uuid

ROOT=Path(__file__).resolve().parents[2]
sys.path[:0]=[str(ROOT/'scripts/project'),str(ROOT/'scripts/screenshots')]
import app_ios_phase_recovery as p
import app_ios_spm_guard as spm
import app_home_supplement as h
import app_supplement_identity as identity
import app_capture as c
import penpot_motif_ios_recovery as r
import penpot_motif_supplement as s
import penpot_motif_android_recovery_test as android


class PhaseFixtureTest(unittest.TestCase):
    def test_exact_native_phase_partition_and_assertions(self):
        for shard in range(5):
            original=h.fixture_text(ROOT,shard)
            phases=p.expected_phases(h,ROOT,shard)
            self.assertEqual(set(phases),{'weekday','saturday','sunday'})
            self.assertEqual({k:len(v['paths']) for k,v in phases.items()},
                             {'weekday':132 if shard==0 else 180,'saturday':8,'sunday':8})
            actual=set()
            for phase,proof in phases.items():
                self.assertFalse(actual.intersection(proof['paths']))
                actual.update(proof['paths'])
                fixture=proof['fixture']
                self.assertIn('expect(studyDay(journalNow()),addDays(day,'+str(p.PHASES[phase][0])+'));',fixture)
                self.assertIn('expect(studyDay(journalNow()),date);',fixture)
                self.assertIn('expect(tester.widget<Text>(header).data,contains(longDate(date)));',fixture)
                self.assertIn('verify(); // The real route/state was unchanged during native capture.',fixture)
                self.assertIn("expect(seen,{for(final theme in ['light','dark']) for(final id in _expected) '$theme/$id'});",fixture)
                self.assertNotIn('visible.onVisibleClock',fixture)
                self.assertIn('if (!_expected.contains(_scheduleId(variant))) continue;',fixture)
                self.assertEqual(proof['fixtureSHA256'],hashlib.sha256(fixture.encode()).hexdigest())
                self.assertNotEqual(fixture,original)
                self.assertIn('final day = DateTime(2026, 11, 18);',fixture)
            self.assertEqual(actual,h.required(shard))
            self.assertEqual(len({v['fixtureSHA256'] for v in phases.values()}),3)
        with self.assertRaises(ValueError):p.phase_fixture('invalid',h.scenes(0),'weekday')
        with self.assertRaises(ValueError):p.phase_ids(h.scenes(0),'noday')
        with self.assertRaises(ValueError):p.phase_ids(h.scenes(0)+h.scenes(0),'saturday')

    def test_clock_patch_is_restored_even_on_failure(self):
        class Fake:
            def capture_clock(self,_):return 'original'
            def allowed_scenes(self,_,**__):return {'old'}
        fixture=Fake()
        with self.assertRaisesRegex(RuntimeError,'actual failure'):
            with p.temporary_clock(fixture,fixture,p.PHASES['saturday'][1],['new']):
                self.assertEqual(fixture.capture_clock(None),'2026-11-21T08:10:00Z')
                self.assertEqual(fixture.allowed_scenes(None),{'new'})
                raise RuntimeError('actual failure')
        self.assertEqual(fixture.capture_clock(None),'original')
        self.assertEqual(fixture.allowed_scenes(None),{'old'})


class WorkflowTest(unittest.TestCase):
    def test_derived_workflow_and_shell(self):
        original=(ROOT/r.CAPTURE_WORKFLOW).read_bytes()
        observed=(ROOT/r.RECOVERY_WORKFLOW).read_bytes()
        self.assertEqual(observed,r.render_workflow(original))
        text=observed.decode()
        self.assertNotIn('  app_android:',text);self.assertNotIn('  apple:',text);self.assertNotIn('  android_motifs:',text)
        self.assertIn('ref: ${{ env.SOURCE_SHA }}',text)
        self.assertIn('shard: ${{ fromJSON(needs.plan.outputs.shards) }}',text)
        for i,line in enumerate(text.splitlines()):
            lines=text.splitlines()
            if line.endswith('run: |'):
                base=len(line)-len(line.lstrip());body=[]
                for more in lines[i+1:]:
                    if more.strip() and len(more)-len(more.lstrip())<=base:break
                    body.append(more)
                subprocess.run(['bash','-n'],input=textwrap.dedent('\n'.join(body))+'\n',text=True,check=True)
            if 'python3 - <<\'PY_GATE\'' in line:
                snippet=[]
                for more in text.splitlines()[i+1:]:
                    if more.strip()=='PY_GATE':break
                    snippet.append(more)
                compiled=textwrap.dedent('\n'.join(snippet))
                compile(compiled,'<generated recovery plan>','exec')
                self.assertIn("+'\\n'",compiled)
        implementation=[(ROOT/a).read_bytes() for a in (r.PLAN_MODULE,r.RECOVERY_MODULE,r.SPM_MODULE)]
        with patch.object(r,'git_file',side_effect=[original,observed,*implementation]):
            self.assertEqual(r.verified_workflow('a'*40),hashlib.sha256(observed).hexdigest())
        with patch.object(r,'git_file',side_effect=[original,observed+b'\n# change',*implementation]):
            with self.assertRaisesRegex(ValueError,'workflow changes'):r.verified_workflow('a'*40)
        with patch.object(r,'git_file',side_effect=[original,observed,implementation[0],implementation[1]+b'\n# changed',implementation[2]]):
            with self.assertRaisesRegex(ValueError,'Unreviewed'):r.verified_workflow('a'*40)
        with patch.object(r,'git_file',side_effect=[original,observed,implementation[0],implementation[1],implementation[2]+b'\n# changed']):
            with self.assertRaisesRegex(ValueError,'Unreviewed'):r.verified_workflow('a'*40)


class NativeProofTest(unittest.TestCase):
    def test_three_phase_receipts_and_fail_closed_files(self):
        n=4;run=p.ORIGINAL_RUN+10;rev='c'*40
        specs=p.expected_phases(h,ROOT,n)
        orig=dict(supplementShard=n,supplementSceneSetSha256=identity.sha(identity.scene_set(n)),supplementFixtureSha256=h.fixture_sha256(ROOT,n))
        device=dict(model='iPhone 17',environment='iOS Simulator',os='26.2')
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            (root/'device.json').write_bytes(p.json_bytes(device))
            for font in c.FONTS:
                path=root/font;path.parent.mkdir(exist_ok=True);path.write_bytes(b'TEST ONLY')
            native={}
            raw=json.dumps(dict(version=3,pins=[dict(identity=n,kind='remoteSourceControl',location=url,
                state=dict(revision=str(i+1)*40,**({'branch':spm.BRANCHES[n]} if n in spm.BRANCHES else {'version':'.'.join(map(str,spm.VERSION_MIN[n]))})))
                for i,(n,url) in enumerate(spm.REMOTES.items())])).encode()
            pins=spm.parse_lock(raw)
            package_proof=dict(lockText=raw.decode(),lockSha256=spm.sha(raw),lockPaths=[spm.LOCK_PATHS[0]],
                pins=pins,checkouts={n:dict(revision=v['revision'],origin=v['origin']) for n,v in pins.items()},
                filePickerManifestSha256=spm.FILE_PICKER_SHA)
            for i,(phase,spec) in enumerate(specs.items()):
                paths={}
                for rel in spec['paths']:
                    f=root/rel;f.parent.mkdir(exist_ok=True)
                    f.write_bytes(('TEST ONLY '+rel).encode());paths[rel]=c.digest(f)
                proof=dict(tag=p.TAG,sourceSHA=p.SOURCE,recipeSHA=p.ORIGINAL_RECIPE,
                           method='simctl io after settled app test callback',model='iPhone 17',
                           runtime='com.apple.CoreSimulator.SimRuntime.iOS-26-2',bundleID='eugggeneee.journal',
                           sourceLockSHA256=p.sha(b'locked'),fixtureSHA256=spec['fixtureSHA256'],
                           udid=str(uuid.UUID(int=i+1)),artworkVariant=0,**orig,
                           installedSHA256={'Info.plist':'1'*64,'Runner':'2'*64,
                                            'Frameworks/App.framework/flutter_assets/kernel_blob.bin':str(i+3)*64})
                native[phase]=dict(clock=spec['clock'], fixtureSHA256=spec['fixtureSHA256'],files=paths,native=proof,spm=deepcopy(package_proof))
            data=dict(schema=p.PROOF_SCHEMA,recovery=p.binding(n,run,rev),originalProof=orig,phases=native)
            def verify(proof=data):
                (root/'proof.json').write_bytes(p.json_bytes(proof))
                with patch.object(p,'original_imports',return_value=(c,h,identity)),patch.object(p.subprocess,'check_output',return_value=b'locked'),patch.object(c,'png'):
                    return p.contents(root,ROOT,ROOT,n,run,rev,decode=True)
            capture=verify();self.assertEqual(capture['sceneCount'],196);self.assertEqual(capture['schema'],p.SCHEMA)
            self.assertEqual(capture['releaseKey'],identity.key(p.ORIGINAL_RECIPE,n))
            for mutate in (
                lambda x:x['phases']['saturday'].__setitem__('clock',p.PHASES['weekday'][1]),
                lambda x:x['phases']['saturday']['native'].__setitem__('fixtureSHA256','0'*64),
                lambda x:x['phases']['sunday']['native'].__setitem__('udid',x['phases']['saturday']['native']['udid']),
                lambda x:x['phases']['sunday']['native'].__setitem__('installedSHA256',x['phases']['saturday']['native']['installedSHA256']),
                lambda x:x['phases'].pop('sunday'),
                lambda x:x['phases']['sunday']['spm'].__setitem__('lockSha256','0'*64),
                lambda x:x['recovery'].__setitem__('runId',p.ORIGINAL_RUN),
                lambda x:x['phases']['saturday']['files'].pop(next(iter(x['phases']['saturday']['files']))),
                lambda x:x['originalProof'].__setitem__('supplementShard',0),
            ):
                changed=deepcopy(data);mutate(changed)
                with self.assertRaises(ValueError):verify(changed)
            drift=deepcopy(data)
            changed_lock=json.loads(package_proof['lockText'])
            changed_lock['pins'][0]['state']['revision']='f'*40
            changed_raw=json.dumps(changed_lock).encode()
            changed_pins=spm.parse_lock(changed_raw)
            drift['phases']['sunday']['spm'].update(lockText=changed_raw.decode(),lockSha256=spm.sha(changed_raw),
                pins=changed_pins,checkouts={n:dict(revision=v['revision'],origin=v['origin']) for n,v in changed_pins.items()})
            with self.assertRaisesRegex(ValueError,'lock differs between native phases'):verify(drift)
            point=root/next(iter(specs['saturday']['paths']))
            original=point.read_bytes();point.write_bytes(b'TAMPERED')
            with self.assertRaises(ValueError):verify()
            point.write_bytes(original);(root/'extra.png').write_bytes(b'TEST ONLY')
            with self.assertRaises(ValueError):verify()


class ThreeRunGateTest(android.RecoveryGateTest):
    def prepare_ios(self, shards=(4,)):
        self.ios_id=self.rid+2;self.ios_revision='c'*40
        self.ios_run=deepcopy(self.repair);self.ios_run.update(id=self.ios_id,head_sha=self.ios_revision,path=r.RECOVERY_WORKFLOW)
        self.ios_jobs=[deepcopy(self.repair_jobs[0])]
        self.ios_jobs[0]['id']=6000
        self.ios_jobs[0]['steps'].append(dict(name=r.CHECK_STEP,conclusion='success'))
        self.ios_assets=[]
        for n in shards:
            name=f'iOS app motifs shard {n}'
            job=next(j for j in self.original_jobs if j['name']==name)
            self.ios_jobs.append(deepcopy(job));self.ios_jobs[-1]['id']=6100+n
            for step in self.ios_jobs[-1]['steps']:
                if step['name']!=r.UPLOAD_STEP:step['name']=r.CAPTURE_STEP
            job['conclusion']='failure'
            job['steps'][0]['conclusion']='failure';job['steps'][-1]['conclusion']='skipped'
            asset=next(a for a in self.original_assets if a['name']==f'app-motif-supplement-ios-shard-{n}-{self.rid}')
            self.original_assets.remove(asset);asset['id']+=6000
            asset['name']=f'app-motif-supplement-ios-shard-{n}-{self.ios_id}'
            asset['workflow_run'].update(id=self.ios_id,head_sha=self.ios_revision)
            self.ios_assets.append(asset)

    def ios_api(self,route):
        prefix=f'actions/runs/{self.ios_id}'
        if route==prefix:return deepcopy(self.ios_run)
        if route.startswith(prefix+'/jobs?'):return dict(total_count=len(self.ios_jobs),jobs=deepcopy(self.ios_jobs))
        if route.startswith(prefix+'/artifacts?'):return dict(total_count=len(self.ios_assets),artifacts=deepcopy(self.ios_assets))
        if route.startswith('actions/artifacts/'):
            for a in self.ios_assets:
                if a['id']==int(route.rsplit('/',1)[1]):return deepcopy(a)
        return super().api(route)

    def three(self):
        with patch.object(s,'api',side_effect=self.ios_api),patch.object(s.baseline_gate,'api',side_effect=self.ios_api),patch.object(android.r,'verified_workflow',return_value='f'*64),patch.object(r,'verified_workflow',return_value='e'*64):
            return s.capture_receipts(self.rid,self.repair_id,self.ios_id)

    def test_exact_three_runs(self):
        self.prepare_ios((2,4))
        origin,art=self.three()
        self.assertEqual(len(art),14)
        self.assertEqual(set(origin['iosRecovery']['originalFailedJobs']),{'2','4'})
        self.assertEqual(art['portrait-4']['run'],self.ios_id)
        self.assertEqual(art['portrait-2']['run'],self.ios_id)
        self.assertEqual(art['portrait-3']['run'],self.rid)
        self.assertEqual(art['pixel_6']['run'],self.repair_id)
        self.assertEqual(len({a['id'] for a in art.values()}),14)

    def test_reject_successful_shard_replacement_and_stale_or_extra(self):
        self.prepare_ios()
        self.ios_jobs[-1]['name']='iOS app motifs shard 3'
        with self.assertRaises(ValueError):self.three()
        self.ios_jobs[-1]['name']='iOS app motifs shard 4'
        self.ios_assets[0]['expired']=True
        with self.assertRaises(ValueError):self.three()
        self.ios_assets[0]['expired']=False
        self.ios_assets.append(deepcopy(self.ios_assets[0]))
        with self.assertRaises(ValueError):self.three()
        self.ios_assets.pop()
        self.original_assets.append(deepcopy(self.ios_assets[0]));self.original_assets[-1]['name']=f'app-motif-supplement-ios-shard-4-{self.rid}'
        with self.assertRaisesRegex(ValueError,'already uploaded'):self.three()

    def test_missing_or_duplicate_original_success_rejected(self):
        self.prepare_ios()
        asset=next(a for a in self.original_assets if a['name']==f'app-motif-supplement-ios-shard-3-{self.rid}')
        self.original_assets.remove(asset)
        with self.assertRaisesRegex(ValueError,'no unambiguous original artifact'):self.three()
        self.original_assets.append(asset)
        self.original_assets.append(deepcopy(asset))
        with self.assertRaisesRegex(ValueError,'no unambiguous original artifact'):self.three()


# The original module independently runs the inherited Android tests.
for name in dir(android.RecoveryGateTest):
    if name.startswith('test_'):setattr(ThreeRunGateTest,name,None)

if __name__=='__main__':unittest.main()
