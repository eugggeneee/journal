"""Fail-closed alternate runner tests; mock receipts are never native evidence."""
from copy import deepcopy
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import textwrap
import tempfile
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path[:0]=[str(ROOT/'scripts/project'),str(ROOT/'scripts/screenshots')]
import penpot_motif_ios_shard3 as a
import penpot_motif_ios_recovery as old
import penpot_motif_supplement as s
import penpot_motif_ios_recovery_test as existing
import penpot_motif_android_recovery as android


def metadata():
    """Minimal mock shape from exact public attempt1/2/3 metadata, no images."""
    repo=dict(id=a.REPO_ID,full_name=a.REPO)
    run=dict(id=a.SOURCE_RUN,head_sha=a.SOURCE_REV,path=old.RECOVERY_WORKFLOW,head_branch='main',
             event='workflow_dispatch',status='completed',conclusion='failure',run_attempt=3,
             repository=repo,head_repository=repo,html_url='https://github.com/'+a.REPO+'/actions/runs/'+str(a.SOURCE_RUN))
    def job(name,id,conclusion,labels,steps):
        return dict(name=name,id=id,head_sha=a.SOURCE_REV,status='completed',conclusion=conclusion,
                    labels=[labels],steps=steps,started_at='2026-12-29T06:00:00Z',completed_at='2026-12-29T09:30:00Z')
    def step(name,outcome='success',start='2026-12-29T06:00:01Z',end='2026-12-29T06:00:02Z'):
        return dict(name=name,conclusion=outcome,started_at=start,completed_at=end)
    rows=[job('plan',a.SOURCE_PLAN_JOB,'success','ubuntu-latest',[step(a.RELEASE_STEP),step(old.CHECK_STEP)]),
          job(a.JOB,a.FAILED_JOB,'failure',a.OLD_RUNNER,[step(old.CAPTURE_STEP,'failure'),step(old.UPLOAD_STEP,'skipped')])]
    artifacts=[]
    for n,e in a.RETAINED.items():
        rows.append(job(f'iOS app motifs shard {n}',e['jobId'],'success',a.OLD_RUNNER,
                        [step(old.CAPTURE_STEP,end=e['uploadStartedAt']),
                         step(old.UPLOAD_STEP,start=e['uploadStartedAt'],end=e['uploadCompletedAt'])]))
        artifacts.append(dict(id=e['id'],name=f'app-motif-supplement-ios-shard-{n}-{a.SOURCE_RUN}',
            size_in_bytes=e['size'],digest=e['digest'],created_at=e['createdAt'],expired=False,
            workflow_run=dict(id=a.SOURCE_RUN,repository_id=a.REPO_ID,head_repository_id=a.REPO_ID,
                              head_sha=a.SOURCE_REV,head_branch='main')))
    prefix=f'actions/runs/{a.SOURCE_RUN}'
    all={prefix:run,prefix+'/attempts/1/jobs?per_page=100':dict(total_count=4,jobs=rows),
         prefix+'/artifacts?per_page=100':dict(total_count=2,artifacts=deepcopy(artifacts))}
    for n,jid in enumerate(a.CANCELLED_JOBS,2):
        later=deepcopy(rows)
        later[1]=job(a.JOB,jid,'cancelled',a.OLD_RUNNER,[])
        # GitHub assigns copied successful job IDs; don't trust those as upload proof.
        for j in later:
            if j['name']!=a.JOB:j['id']+=n*100
        all[prefix+f'/attempts/{n}/jobs?per_page=100']=dict(total_count=4,jobs=later)
    for item in artifacts:all['actions/artifacts/'+str(item['id'])]=item
    intel_root=f'actions/runs/{a.INTEL_RUN}'
    intel_run=dict(run,id=a.INTEL_RUN,head_sha=a.INTEL_REV,path=a.WORKFLOW,run_attempt=1)
    p=job('plan',a.INTEL_PLAN,'success','ubuntu-latest',[step(a.RELEASE_STEP),step(a.CHECK_STEP)])
    j=job(a.JOB,a.INTEL_JOB,'failure',a.INTEL_RUNNER,[
        step(old.CAPTURE_STEP,'failure',a.intel_binding()['captureStartedAt'],a.intel_binding()['captureCompletedAt']),
        step(old.UPLOAD_STEP,'skipped')])
    p['head_sha']=j['head_sha']=a.INTEL_REV
    all.update({intel_root:intel_run,intel_root+'/attempts/1/jobs?per_page=100':dict(total_count=2,jobs=[p,j]),
                intel_root+'/artifacts?per_page=100':dict(total_count=0,artifacts=[])})
    arm_root=f'actions/runs/{a.ARM_CANCEL_RUN}'
    arm_run=dict(run,id=a.ARM_CANCEL_RUN,head_sha=a.ARM_CANCEL_REV,path=a.WORKFLOW,run_attempt=1)
    expected=a.arm_binding()
    p=job('plan',a.ARM_CANCEL_PLAN,'success','ubuntu-latest',
          [step(a.RELEASE_STEP),step(old.CHECK_STEP),step(a.CHECK_STEP)])
    j=job(a.JOB,a.ARM_CANCEL_JOB,'cancelled',a.ARM_RUNNER,[])
    p.update(head_sha=a.ARM_CANCEL_REV,started_at=expected['planStartedAt'],completed_at=expected['planCompletedAt'])
    j.update(head_sha=a.ARM_CANCEL_REV,started_at=expected['jobStartedAt'],completed_at=expected['jobCompletedAt'],
             runner_id=0,runner_name='',runner_group_id=0,runner_group_name='')
    all.update({arm_root:arm_run,arm_root+'/attempts/1/jobs?per_page=100':dict(total_count=2,jobs=[p,j]),
                arm_root+'/artifacts?per_page=100':dict(total_count=0,artifacts=[])})
    last_root=f'actions/runs/{a.ARM_LAST_RUN}'
    last_run=dict(run,id=a.ARM_LAST_RUN,head_sha=a.ARM_LAST_REV,path=a.WORKFLOW,run_attempt=1)
    expected=a.arm_last_binding()
    p=job('plan',a.ARM_LAST_PLAN,'success','ubuntu-latest',
          [step(a.RELEASE_STEP),step(old.CHECK_STEP),step(a.CHECK_STEP)])
    j=job(a.JOB,a.ARM_LAST_JOB,'cancelled',a.ARM_RUNNER,[])
    p.update(head_sha=a.ARM_LAST_REV,started_at=expected['planStartedAt'],completed_at=expected['planCompletedAt'])
    j.update(head_sha=a.ARM_LAST_REV,started_at=expected['jobStartedAt'],completed_at=expected['jobCompletedAt'],
             runner_id=0,runner_name='',runner_group_id=0,runner_group_name='')
    all.update({last_root:last_run,last_root+'/attempts/1/jobs?per_page=100':dict(total_count=2,jobs=[p,j]),
                last_root+'/artifacts?per_page=100':dict(total_count=0,artifacts=[])})
    return all


class SourceReceiptTest(unittest.TestCase):
    def setUp(self):self.data=metadata();self.prefix=f'actions/runs/{a.SOURCE_RUN}'
    def receipt(self):return a.source_receipt(lambda k:deepcopy(self.data[k]),lambda _:a.SOURCE_WORKFLOW_SHA,lambda _:a.INTEL_WORKFLOW_SHA,lambda _:a.ARM_CANCEL_WORKFLOW_SHA,lambda _:a.ARM_LAST_WORKFLOW_SHA)
    def test_retains_attempt1_success_only(self):
        _,jobs,art,receipt=self.receipt()
        self.assertEqual(receipt,a.source_binding())
        self.assertEqual({x['id'] for x in art},{18122307319,18125561660})
        self.assertEqual({x['id'] for x in jobs if x['name'] in ('iOS app motifs shard 2','iOS app motifs shard 4')},
                         {162291667477,162291667449})
    def test_duplicate_alternate_dispatch_refused(self):
        rows=[dict(id=1,status='in_progress',conclusion=None),
              dict(id=a.INTEL_RUN,status='completed',conclusion='failure',head_sha=a.INTEL_REV,run_attempt=1),
              dict(id=a.ARM_CANCEL_RUN,status='completed',conclusion='failure',head_sha=a.ARM_CANCEL_REV,run_attempt=1),
              dict(id=a.ARM_LAST_RUN,status='completed',conclusion='failure',head_sha=a.ARM_LAST_REV,run_attempt=1)]
        def get(_):return dict(total_count=len(rows),workflow_runs=rows)
        a.reject_duplicate_dispatch(get,1)
        for status,conclusion in (('queued',None),('in_progress',None),('completed','success')):
            rows.append(dict(id=2,status=status,conclusion=conclusion))
            with self.assertRaisesRegex(ValueError,'already succeeded'):a.reject_duplicate_dispatch(get,1)
            rows.pop()
        rows.append(dict(id=2,status='completed',conclusion='failure'))
        with self.assertRaises(ValueError):a.reject_duplicate_dispatch(get,1)
        rows.pop()
        for field,value in [('run_attempt',2),('head_sha','0'*40),('conclusion','cancelled'),('status','in_progress')]:
            before=rows[-1][field]
            rows[-1][field]=value
            with self.assertRaises(ValueError):a.reject_duplicate_dispatch(get,1)
            rows[-1][field]=before
        rows.pop()
        with self.assertRaises(ValueError):a.reject_duplicate_dispatch(get,1)


    def test_intel_failure_is_exact_and_no_artifacts(self):
        key=f'actions/runs/{a.INTEL_RUN}'
        self.assertEqual(self.receipt()[3]['intelFailure'],a.intel_binding())
        for obj,field,value in [
            (self.data[key],'conclusion','success'),
            (self.data[key],'head_sha','0'*40),
            (self.data[key+'/attempts/1/jobs?per_page=100']['jobs'][1],'labels',[a.ARM_RUNNER]),
            (self.data[key+'/attempts/1/jobs?per_page=100']['jobs'][1]['steps'][0],'conclusion','success'),
            (self.data[key+'/artifacts?per_page=100'],'artifacts',[{'id':1}]),
        ]:
            with self.subTest(field=field):
                before=obj[field];obj[field]=value
                with self.assertRaises(ValueError):self.receipt()
                obj[field]=before
    def test_arm_cancellation_requires_zero_runner_steps_and_artifacts(self):
        key=f'actions/runs/{a.ARM_CANCEL_RUN}'
        data=self.data[key+'/attempts/1/jobs?per_page=100']
        p,j=data['jobs']
        self.assertEqual(self.receipt()[3]['armUnassigned'],a.arm_binding())
        for obj,field,value in [
            (self.data[key],'conclusion','success'),
            (self.data[key],'run_attempt',2),
            (self.data[key],'head_sha','0'*40),
            (j,'runner_id',123),
            (j,'runner_name','GitHub Actions 123'),
            (j,'runner_group_id',123),
            (j,'runner_group_name','GitHub Actions'),
            (j,'steps',[{'name':'Set up job','conclusion':'success'}]),
            (j,'steps',None),
            (j,'conclusion','failure'),
            (j,'labels',['macos-26-intel']),
            (j,'started_at','2026-12-29T12:01:38Z'),
            (p,'conclusion','cancelled'),
            (p['steps'][1],'conclusion','skipped'),
            (self.data[key+'/artifacts?per_page=100'],'artifacts',[{'id':1}]),
        ]:
            with self.subTest(field=field,value=value):
                before=obj[field];obj[field]=value
                with self.assertRaises(ValueError):self.receipt()
                obj[field]=before
        with self.assertRaisesRegex(ValueError,'Previous ARM workflow differs'):
            a.arm_cancellation_receipt(lambda k:self.data[k],lambda _:'0'*64)

    def test_latest_arm_cancellation_is_independently_bound(self):
        key=f'actions/runs/{a.ARM_LAST_RUN}'
        p,j=self.data[key+'/attempts/1/jobs?per_page=100']['jobs']
        self.assertEqual(self.receipt()[3]['armUnassignedFinal'],a.arm_last_binding())
        for obj,field,value in [
            (self.data[key],'run_attempt',2),(self.data[key],'head_sha','0'*40),
            (j,'runner_id',123),(j,'steps',[{'name':'Set up job'}]),
            (j,'runner_name','GitHub Actions 123'),(j,'runner_group_id',123),
            (j,'labels',[a.RUNNER]),(j,'conclusion','failure'),
            (p,'conclusion','cancelled'),(self.data[key+'/artifacts?per_page=100'],'artifacts',[{'id':1}]),
        ]:
            with self.subTest(field=field,value=value):
                before=obj[field];obj[field]=value
                with self.assertRaises(ValueError):self.receipt()
                obj[field]=before
        with self.assertRaisesRegex(ValueError,'Previous ARM workflow differs'):
            a.arm_cancellation_receipt(lambda k:self.data[k],lambda _:'0'*64,last=True)

    def test_reject_any_retry_executed_without_known_authorization(self):
        self.data[self.prefix+'/attempts/3/jobs?per_page=100']['jobs'][1]['steps']=[dict(name='Set up job')]
        with self.assertRaisesRegex(ValueError,'actually executed'):self.receipt()
    def test_reject_forged_stale_extra_or_cancelled_original(self):
        mutations=[
            (self.data[self.prefix],'run_attempt',4),
            (self.data[self.prefix],'head_sha','0'*40),
            (self.data[self.prefix+'/attempts/1/jobs?per_page=100']['jobs'][2],'id',1),
            (self.data[self.prefix+'/attempts/1/jobs?per_page=100']['jobs'][2],'conclusion','cancelled'),
            (self.data[self.prefix+'/attempts/1/jobs?per_page=100']['jobs'][1]['steps'][1],'conclusion','success'),
            (self.data['actions/artifacts/18122307319'],'digest','sha256:'+'1'*64),
            (self.data['actions/artifacts/18125561660'],'expired',True),
            (self.data['actions/artifacts/18125561660']['workflow_run'],'head_sha','b'*40),
            (self.data[self.prefix+'/artifacts?per_page=100'],'total_count',3),
        ]
        for obj,key,value in mutations:
            with self.subTest(key=key,value=value):
                before=obj[key];obj[key]=value
                with self.assertRaises(ValueError):self.receipt()
                obj[key]=before
        with self.assertRaisesRegex(ValueError,'workflow differs'):
            a.source_receipt(lambda k:self.data[k],lambda _:'0'*64)


class WorkflowTest(unittest.TestCase):
    def test_exact_derivation_only_shard3_on_alternate_runner(self):
        original=(ROOT/old.CAPTURE_WORKFLOW).read_bytes();observed=(ROOT/a.WORKFLOW).read_bytes()
        self.assertEqual(observed,a.render_workflow(original))
        text=observed.decode()
        self.assertEqual(text.count('shard: [3]'),1);self.assertEqual(text.count('runs-on: macos-26-intel\n'),1)
        self.assertNotIn('inputs.app_ios_runner',text);self.assertNotIn('  app_android:',text)
        self.assertEqual(text.count('app_ios_intel_direct.py capture'),1)
        self.assertIn('group: journal-beta27-variation-ios-recovery',text)
        self.assertIn('git -C capture-app diff --exit-code HEAD -- lib assets scripts/widgets',text)
        self.assertIn("latest_published('beta'",text)
        self.assertIn("GITHUB_RUN_ATTEMPT']=='1'",text)
        self.assertIn('verified both unassigned ARM cancellations',text)
        self.assertIn('timeout-minutes: 190',text)
        for i,line in enumerate(text.splitlines()):
            lines=text.splitlines()
            if line.endswith('run: |'):
                base=len(line)-len(line.lstrip());body=[]
                for more in lines[i+1:]:
                    if more.strip() and len(more)-len(more.lstrip())<=base:break
                    body.append(more)
                subprocess.run(['bash','-n'],input=textwrap.dedent('\n'.join(body))+'\n',text=True,check=True)
            if "python3 - <<'PY" in line:
                stop=line.split("<<'",1)[1][:-1];snippet=[]
                for more in lines[i+1:]:
                    if more.strip()==stop:break
                    snippet.append(more)
                compile(textwrap.dedent('\n'.join(snippet)),'<workflow>','exec')
        with patch.object(old,'git_file',side_effect=[original,observed,(ROOT/a.MODULE).read_bytes(),(ROOT/a.VM_RETRY).read_bytes(),(ROOT/a.INTEL_DIRECT).read_bytes()]),patch.object(old,'verified_workflow') as previous:
            self.assertEqual(a.verified_workflow('b'*40),hashlib.sha256(observed).hexdigest());previous.assert_called_once_with('b'*40)
        with patch.object(old,'git_file',side_effect=[original,observed.replace(b'shard: [3]',b'shard: [2,3,4]')]),self.assertRaisesRegex(ValueError,'workflow changes'):
            a.verified_workflow('b'*40)


class AlternateIntegrationTest(unittest.TestCase):
    def setUp(self):
        f=existing.ThreeRunGateTest();f.setUp();f.prepare_ios((2,3,4))
        self.original=f;self.source=metadata();self.fresh=70001;self.revision='d'*40
        original_repo=dict(id=a.REPO_ID,full_name=a.REPO)
        for run in (f.orig,f.repair):run.update(repository=original_repo,head_repository=original_repo)
        for artifact in f.original_assets+f.repair_assets:
            artifact['workflow_run'].update(repository_id=a.REPO_ID,head_repository_id=a.REPO_ID)
        self.fresh_run=deepcopy(f.repair);self.fresh_run.update(id=self.fresh,head_sha=self.revision,path=a.WORKFLOW)
        self.jobs=[deepcopy(f.ios_jobs[0]),deepcopy(f.ios_jobs[2])]
        self.jobs[0]['steps'].append(dict(name=a.CHECK_STEP,conclusion='success'))
        self.jobs[1]['labels']=[a.RUNNER];self.jobs[1]['id']=70002
        self.assets=[deepcopy(f.ios_assets[1])]
        self.assets[0].update(id=70003,name=f'app-motif-supplement-ios-shard-3-{self.fresh}')
        self.assets[0]['workflow_run'].update(id=self.fresh,head_sha=self.revision,repository_id=a.REPO_ID,head_repository_id=a.REPO_ID)
    def api(self,route):
        if route in self.source:return deepcopy(self.source[route])
        prefix=f'actions/runs/{self.fresh}'
        if route==prefix:return deepcopy(self.fresh_run)
        if route.startswith(prefix+'/jobs?'):return dict(total_count=len(self.jobs),jobs=deepcopy(self.jobs))
        if route.startswith(prefix+'/artifacts?'):return dict(total_count=len(self.assets),artifacts=deepcopy(self.assets))
        if route.startswith('actions/artifacts/') and any(str(x['id'])==route.rsplit('/',1)[1] for x in self.assets):
            return deepcopy(next(x for x in self.assets if str(x['id'])==route.rsplit('/',1)[1]))
        return self.original.api(route)
    def verify(self):
        f=self.original;actual=a.source_receipt
        with patch.object(s,'api',side_effect=self.api),patch.object(s.baseline_gate,'api',side_effect=self.api),patch.object(android,'verified_workflow',return_value='f'*64),patch.object(a,'verified_workflow',return_value='e'*64),patch.object(a,'source_receipt',side_effect=lambda get:actual(get,lambda _:a.SOURCE_WORKFLOW_SHA,lambda _:a.INTEL_WORKFLOW_SHA,lambda _:a.ARM_CANCEL_WORKFLOW_SHA,lambda _:a.ARM_LAST_WORKFLOW_SHA)):
            return s.capture_receipts(f.rid,f.repair_id,a.SOURCE_RUN,None,self.fresh)
    def test_fourteen_actual_artifact_slots_split_across_source_runs(self):
        origin,art=self.verify()
        self.assertEqual(len(art),14);self.assertEqual(len({x['id'] for x in art.values()}),14)
        self.assertEqual(art['portrait-2']['id'],18122307319)
        self.assertEqual(art['portrait-4']['id'],18125561660)
        self.assertEqual(art['portrait-3']['id'],70003)
        self.assertEqual(art['portrait-3']['workflowRevision'],self.revision)
        self.assertEqual(art['portrait-2']['workflowRevision'],a.SOURCE_REV)
        self.assertEqual(origin['iosRecovery']['alternateShard3']['id'],self.fresh)
        self.assertEqual(a.validate_plan_binding(origin['iosRecovery'],art)['runner'],a.RUNNER)
        forged=deepcopy(art);binding=deepcopy(origin['iosRecovery'])
        binding['alternateShard3']['id']=a.ARM_LAST_RUN
        forged['portrait-3']['run']=a.ARM_LAST_RUN
        forged['portrait-3']['name']=f'app-motif-supplement-ios-shard-3-{a.ARM_LAST_RUN}'
        with self.assertRaises(ValueError):a.validate_plan_binding(binding,forged)
        bad=deepcopy(art);bad['portrait-3']['run']=a.SOURCE_RUN
        with self.assertRaises(ValueError):a.validate_plan_binding(origin['iosRecovery'],bad)
        bad=deepcopy(art);bad['portrait-2']['jobId']+=100
        with self.assertRaises(ValueError):a.validate_plan_binding(origin['iosRecovery'],bad)
    def test_plan_recheck_binds_fresh_revision_and_explicit_argument(self):
        captured=self.verify();base='a'*40;f=self.original
        with patch.dict(os.environ,{'GITHUB_REPOSITORY':s.REPO}),patch.object(s,'normalized_release',return_value={'release':'test-only'}),patch.object(s,'capture_receipts',return_value=captured),patch.object(s.subprocess,'run') as ancestry:
            data=s.plan(f.rid,base,f.repair_id,a.SOURCE_RUN,ios_shard3_rid=self.fresh)
        checked=[c.args[0][3] for c in ancestry.call_args_list]
        self.assertIn(self.revision,checked);self.assertIn(a.SOURCE_REV,checked)
        with tempfile.TemporaryDirectory() as tmp:
            plan=Path(tmp)/'plan.json';plan.write_text(json.dumps(data))
            with patch.object(s,'plan',return_value=data) as replay:
                self.assertEqual(s.live_plan(plan),data)
                replay.assert_called_once_with(f.rid,base,f.repair_id,a.SOURCE_RUN,ios_shard3_rid=self.fresh)
            tampered=deepcopy(data);tampered['artifacts']['portrait-2']['run']=self.fresh;plan.write_text(json.dumps(tampered))
            with patch.object(s,'plan',return_value=data),self.assertRaisesRegex(ValueError,'receipts changed'):
                s.live_plan(plan)

    def test_reject_wrong_runner_extra_or_missing_fresh_steps(self):
        for label in (a.OLD_RUNNER,a.ARM_RUNNER,'macos-15-intel','macos-latest','xcode-27'):
            self.jobs[1]['labels']=[label]
            with self.assertRaisesRegex(ValueError,'different runner'):self.verify()
        self.jobs[1]['labels']=[a.RUNNER];self.jobs[1]['steps'][0]['conclusion']='skipped'
        with self.assertRaises(ValueError):self.verify()
        self.jobs[1]['steps'][0]['conclusion']='success';self.assets.append(deepcopy(self.assets[0]))
        with self.assertRaisesRegex(ValueError,'only one'):self.verify()


if __name__=='__main__':unittest.main()
