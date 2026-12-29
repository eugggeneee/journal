"""Exact iPad-only recovery and four-run custody gates, synthetic API fixtures only."""
from copy import deepcopy
import hashlib
from pathlib import Path
import subprocess
import sys
import textwrap
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/project'))
import penpot_motif_ipad_recovery as p
import penpot_motif_supplement as s
import penpot_motif_ios_recovery as ios
import penpot_motif_ios_recovery_test as fixtures


class RecipeTest(unittest.TestCase):
    def test_exact_workflow_and_budgets(self):
        original=(ROOT/p.CAPTURE_WORKFLOW).read_bytes()
        observed=(ROOT/p.RECOVERY_WORKFLOW).read_bytes()
        self.assertEqual(observed,p.render_workflow(original))
        text=observed.decode()
        self.assertIn('device: [iPad]',text)
        self.assertNotIn('  app_ios:',text)
        self.assertNotIn('  app_android:',text)
        self.assertNotIn('  android_motifs:',text)
        self.assertIn('runs-on: xcode-27',text)
        self.assertIn('timeout-minutes: 120',text)
        self.assertIn('name: '+p.VERIFY_STEP+'\n        timeout-minutes: 30',text)
        self.assertIn('name: widget-motif-supplement-ios-partial-preverify-iPad-${{ github.run_id }}',text)
        self.assertLess(text.index(p.RAW_STEP),text.index(p.VERIFY_STEP))
        self.assertLess(text.index(p.VERIFY_STEP),text.index(p.UPLOAD_STEP))
        self.assertIn('python3 "$GITHUB_WORKSPACE/recipe/scripts/acceptance/motif_supplement.py" verify',text)
        self.assertIn('bash scripts/acceptance/apple.sh full "$DEVICE"',text)
        lines=text.splitlines()
        for i,line in enumerate(lines):
            if line.endswith('run: |'):
                base=len(line)-len(line.lstrip());body=[]
                for more in lines[i+1:]:
                    if more.strip() and len(more)-len(more.lstrip())<=base:break
                    body.append(more)
                subprocess.run(['bash','-n'],input=textwrap.dedent('\n'.join(body))+'\n',text=True,check=True)
            if "python3 - <<'PY_" in line:
                end=line.split("'")[1];body=[]
                for more in lines[i+1:]:
                    if more.strip()==end:break
                    body.append(more)
                compile(textwrap.dedent('\n'.join(body)),'<exact inline recovery proof>','exec')
        implementation=(ROOT/p.MODULE).read_bytes()
        with patch.object(p,'git_file',side_effect=[original,observed,implementation]):
            self.assertEqual(p.verified_workflow('a'*40),hashlib.sha256(observed).hexdigest())
        with patch.object(p,'git_file',side_effect=[original,observed.replace(b'timeout-minutes: 30',b'timeout-minutes: 40'),implementation]):
            with self.assertRaisesRegex(ValueError,'workflow changes'):p.verified_workflow('a'*40)
        with patch.object(p,'git_file',side_effect=[original,observed,implementation+b'\n# changed']):
            with self.assertRaisesRegex(ValueError,'Unreviewed'):p.verified_workflow('a'*40)


class ArtifactOnlyTest(unittest.TestCase):
    def test_companion_workflow_has_no_repo_write_path(self):
        text=(ROOT/'.github/workflows/variations-beta27-current.yml').read_text()
        for forbidden in ('contents: write','publish_branch','git push','git lfs push',
                          'git -c user.name','git add ','git lfs track','gh auth setup-git'):
            self.assertNotIn(forbidden,text)
        self.assertEqual(text.count('contents: read'),2)
        self.assertIn('persist-credentials: false',text)
        self.assertIn('for verb in consolidate verify-consolidated; do',text)
        self.assertIn('penpot_motif_supplement.py recheck',text)
        self.assertIn('git show "HEAD:design/penpot/Journal-1.1.1-beta.27.penpot" | grep -Fx',text)
        self.assertIn('args+=(--ipad-recovery-run "$IPAD_RECOVERY_RUN")',text)
        self.assertEqual(text.count('actions/upload-artifact@330a01c490aca151604b8cf639adc76d48f6c5d4'),1)
        self.assertIn('penpot-beta27-single-current-handoff',text)
        self.assertIn('penpot_beta27_promote.py "$out" "$RUNNER_TEMP/plan.json"',text)
        self.assertIn('git diff --exit-code HEAD --',text)
        lines=text.splitlines()
        for i,line in enumerate(lines):
            if line.endswith('run: |'):
                base=len(line)-len(line.lstrip());body=[]
                for more in lines[i+1:]:
                    if more.strip() and len(more)-len(more.lstrip())<=base:break
                    body.append(more)
                subprocess.run(['bash','-n'],input=textwrap.dedent('\n'.join(body))+'\n',text=True,check=True)


class FourRunGateTest(fixtures.ThreeRunGateTest):
    def prepare_pad(self):
        self.prepare_ios((2,3,4))
        self.orig['run_attempt']=3
        self.pad_id=self.rid+3;self.pad_revision='d'*40
        self.pad_run=deepcopy(self.repair);self.pad_run.update(id=self.pad_id,head_sha=self.pad_revision,path=p.RECOVERY_WORKFLOW)
        job=next(j for j in self.original_jobs if j['name']==p.JOB)
        worker=deepcopy(job);worker['id']=7100
        worker['steps']=[dict(name=x,conclusion='success',started_at='2026-12-28T09:59:50Z',completed_at='2026-12-28T10:00:10Z') for x in p.RECOVERED_STEPS]
        job.update(id=p.ORIGINAL_JOB,conclusion='cancelled',steps=[dict(name=p.FULL_STEP,conclusion='success'),
                  dict(name=p.VERIFY_STEP,conclusion='failure'),dict(name=p.UPLOAD_STEP,conclusion='skipped')])
        self.pad_jobs=[deepcopy(self.ios_jobs[0]),worker]
        self.pad_jobs[0]['id']=7000;self.pad_jobs[0]['steps'][-1]['name']=p.CHECK_STEP
        asset=next(a for a in self.original_assets if a['name']==f'widget-motif-supplement-ios-iPad-{self.rid}')
        self.original_assets.remove(asset);asset['id']+=7000
        asset['name']=f'widget-motif-supplement-ios-iPad-{self.pad_id}'
        asset['workflow_run'].update(id=self.pad_id,head_sha=self.pad_revision)
        raw=deepcopy(asset);raw['id']+=1;raw['name']=p.raw_name(self.pad_id)
        self.pad_assets=[asset,raw]

    def pad_api(self,route):
        prefix=f'actions/runs/{self.pad_id}'
        if route==prefix:return deepcopy(self.pad_run)
        if route.startswith(prefix+'/jobs?'):return dict(total_count=len(self.pad_jobs),jobs=deepcopy(self.pad_jobs))
        if route.startswith(prefix+'/artifacts?'):return dict(total_count=len(self.pad_assets),artifacts=deepcopy(self.pad_assets))
        if route.startswith('actions/artifacts/'):
            for a in self.pad_assets:
                if a['id']==int(route.rsplit('/',1)[1]):return deepcopy(a)
        return super().ios_api(route)

    def four(self):
        with patch.object(s,'api',side_effect=self.pad_api),patch.object(s.baseline_gate,'api',side_effect=self.pad_api),patch.object(fixtures.android.r,'verified_workflow',return_value='f'*64),patch.object(ios,'verified_workflow',return_value='e'*64),patch.object(p,'verified_workflow',return_value='d'*64):
            return s.capture_receipts(self.rid,self.repair_id,self.ios_id,self.pad_id)

    def test_four_runs_exact_fourteen_unique_complete_artifacts(self):
        self.prepare_pad()
        origin,art=self.four()
        self.assertEqual(len(art),14)
        self.assertEqual(len({a['id'] for a in art.values()}),14)
        self.assertEqual(art['iPad']['run'],self.pad_id)
        self.assertEqual(art['iPhone']['run'],self.rid)
        self.assertEqual(art['portrait-4']['run'],self.ios_id)
        self.assertEqual(art['pixel_6']['run'],self.repair_id)
        self.assertNotIn(self.pad_assets[1]['id'],{a['id'] for a in art.values()})
        self.assertEqual(origin['ipadRecovery']['diagnosisOnly']['id'],self.pad_assets[1]['id'])
        self.assertEqual(origin['ipadRecovery']['originalFailedJob']['jobId'],p.ORIGINAL_JOB)
        s._check_native_binding(dict(captureRun=origin),'iPad',dict(recovery=p.expected_native_binding(origin['ipadRecovery'])))
        for d,receipt in (('iPad',{}),('iPhone',dict(recovery=p.expected_native_binding(origin['ipadRecovery']))),
                          ('iPad',dict(recovery=dict(p.expected_native_binding(origin['ipadRecovery']),runId=self.rid)))):
            with self.assertRaises(ValueError):s._check_native_binding(dict(captureRun=origin),d,receipt)

    def test_fresh_seal_is_complete_artifact_only_original_binding_preserved(self):
        import penpot_motif_ipad_seal as seal
        from penpot_motif_ipad_seal_test import Attempt1ReceiptTest
        source_fixture=Attempt1ReceiptTest();source_fixture.setUp()
        source=source_fixture.verify()
        self.prepare_pad()
        self.pad_run['path']=seal.WORKFLOW
        worker=deepcopy(self.pad_jobs[1]);worker['name']=seal.JOB
        worker['steps']=[dict(name=n,conclusion='success',started_at='2026-12-28T09:59:50Z',
                              completed_at='2026-12-28T10:00:10Z') for n in seal.STEPS]
        self.pad_jobs=[worker];self.pad_assets=self.pad_assets[:1]
        with patch.object(seal,'source_receipt',return_value=source),patch.object(seal,'verified_seal_workflow',return_value='d'*64):
            origin,art=self.four()
            self.assertEqual(len(art),14)
            self.assertEqual(art['iPad']['run'],self.pad_id)
            self.assertEqual(origin['ipadRecovery']['sourceReceipt'],source)
            self.assertNotIn(seal.RAW_ID,{a['id'] for a in art.values()})
            s._check_native_binding(dict(captureRun=origin),'iPad',dict(recovery=dict(originalRunId=p.ORIGINAL_RUN,
                 runId=seal.SOURCE_RUN,workflowRevision=seal.SOURCE_REV)))
            with self.assertRaises(ValueError):
                s._check_native_binding(dict(captureRun=origin),'iPad',dict(recovery=dict(originalRunId=p.ORIGINAL_RUN,
                    runId=self.pad_id,workflowRevision=self.pad_revision)))
            worker['steps'][1]['conclusion']='failure'
            with self.assertRaises(ValueError):self.four()

    def test_reject_original_success_or_wrong_failure(self):
        self.prepare_pad()
        job=next(j for j in self.original_jobs if j['name']==p.JOB)
        for key,value in (('id',p.ORIGINAL_JOB+1),('conclusion','success')):
            prior=job[key];job[key]=value
            with self.assertRaises(ValueError):self.four()
            job[key]=prior
        job['steps'][0]['conclusion']='failure'
        with self.assertRaises(ValueError):self.four()
        job['steps'][0]['conclusion']='success'
        self.orig['run_attempt']=4
        with self.assertRaisesRegex(ValueError,'attempt changed'):self.four()
        self.orig['run_attempt']=3
        old=deepcopy(self.pad_assets[0]);old['name']=f'widget-motif-supplement-ios-iPad-{self.rid}';self.original_assets.append(old)
        with self.assertRaises(ValueError):self.four()

    def test_reject_partial_substitution_extra_job_missing_verification(self):
        self.prepare_pad()
        complete=self.pad_assets.pop(0)
        with self.assertRaisesRegex(ValueError,'artifact set'):self.four()
        self.pad_assets.insert(0,complete)
        self.pad_jobs[-1]['steps'][-2]['conclusion']='failure'
        with self.assertRaisesRegex(ValueError,'Required step'):self.four()
        self.pad_jobs[-1]['steps'][-2]['conclusion']='success'
        self.pad_jobs.append(dict(name='unexpected'))
        with self.assertRaisesRegex(ValueError,'plan and native iPad'):self.four()
        self.pad_jobs.pop()
        complete['workflow_run']['head_sha']=self.recipe
        with self.assertRaisesRegex(ValueError,'Wrong recipe/artifact source'):self.four()
        complete['workflow_run']['head_sha']=self.pad_revision
        self.pad_assets[1]['workflow_run']['head_sha']=self.recipe
        with self.assertRaisesRegex(ValueError,'diagnosis-only iPad artifact provenance'):self.four()


for name in dir(fixtures.ThreeRunGateTest):
    if name.startswith('test_'):setattr(FourRunGateTest,name,None)

if __name__=='__main__':unittest.main()
