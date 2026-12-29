"""Exact source receipt predicates; synthetic API fixtures never native evidence."""
from copy import deepcopy
from pathlib import Path
import sys
import unittest

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/project'))
import penpot_motif_ipad_seal as s
import penpot_motif_ipad_recovery as old

class Attempt1ReceiptTest(unittest.TestCase):
    def setUp(self):
        repo=dict(id=s.REPO_ID,full_name=s.REPO)
        self.run=dict(id=s.SOURCE_RUN,head_sha=s.SOURCE_REV,head_branch='main',path=old.RECOVERY_WORKFLOW,
                      event='workflow_dispatch',repository=repo,head_repository=repo,status='completed',conclusion='failure',run_attempt=2)
        self.attempt=dict(self.run,run_attempt=1)
        self.plan=dict(id=s.SOURCE_PLAN_JOB,name='plan',status='completed',conclusion='success',
            steps=[dict(name=n,conclusion='success') for n in ('Подтвердить точный опубликованный релиз и отдельный рецепт',old.CHECK_STEP)])
        steps=[dict(number=i,name='setup',status='completed',conclusion='success') for i in range(1,7)]
        steps += [dict(number=i,name=n,status='completed',conclusion='success') for i,n in enumerate(old.RECOVERED_STEPS[:-1],7)]
        for idx,start,end in ((12,'2026-12-29T06:18:14Z','2026-12-29T06:18:41Z'),
                             (13,'2026-12-29T06:18:41Z',s.RAW_CREATED),
                             (14,s.RAW_CREATED,'2026-12-29T06:19:20Z')):
            steps[idx-1].update(started_at=start,completed_at=end)
        steps.append(dict(number=15,name=old.UPLOAD_STEP,status='in_progress',conclusion=None,
                          started_at='2026-12-29T06:19:20Z',completed_at=None))
        self.job=dict(id=s.SOURCE_JOB,name=old.JOB,status='completed',conclusion='failure',head_sha=s.SOURCE_REV,
                      started_at='2026-12-29T06:11:04Z',completed_at='2026-12-29T07:05:59Z',steps=steps)
        self.raw=dict(id=s.RAW_ID,name=s.RAW_NAME,digest=s.RAW_SHA,size_in_bytes=s.RAW_SIZE,created_at=s.RAW_CREATED,
                      expired=False,workflow_run=dict(id=s.SOURCE_RUN,repository_id=s.REPO_ID,head_repository_id=s.REPO_ID,
                                                     head_branch='main',head_sha=s.SOURCE_REV))
        self.partial=dict(self.raw,id=18124772253,name=f'widget-motif-supplement-ios-partial-iPad-{s.SOURCE_RUN}')
        self.list=[self.raw,self.partial]

    def get(self,route):
        root=f'actions/runs/{s.SOURCE_RUN}'
        if route==root:return deepcopy(self.run)
        if route==root+'/attempts/1':return deepcopy(self.attempt)
        if route==root+'/attempts/1/jobs?per_page=100':return dict(total_count=2,jobs=deepcopy([self.plan,self.job]))
        if route==root+'/artifacts?per_page=100':return dict(total_count=len(self.list),artifacts=deepcopy(self.list))
        if route==f'actions/artifacts/{s.RAW_ID}':return deepcopy(self.raw)
        raise AssertionError(route)

    def verify(self):
        return s.source_receipt(self.get,workflow_check=lambda _:s.SOURCE_WORKFLOW_SHA)

    def test_exact_attempt1_receipt_never_selects_partial(self):
        source=self.verify()
        self.assertEqual(source['rawArtifact']['id'],s.RAW_ID)
        self.assertEqual(source['jobId'],s.SOURCE_JOB)
        self.assertEqual(source['attempt'],1)
        recovery=dict(kind='sealed-preverify',id=999,workflowRevision='a'*40,workflowSha256='b'*64,sourceReceipt=source)
        self.assertEqual(s.validate_plan_binding(recovery),source)
        for key,value in [('id',s.SOURCE_RUN),('workflowRevision','bad')]:
            invalid=dict(recovery);invalid[key]=value
            with self.assertRaises(ValueError):s.validate_plan_binding(invalid)

    def test_failed_or_wrong_attempt_or_recipe_rejected(self):
        self.attempt['run_attempt']=2
        with self.assertRaisesRegex(ValueError,'attempt'):self.verify()
        self.attempt['run_attempt']=1
        self.job['steps'][13]['conclusion']='failure'
        with self.assertRaisesRegex(ValueError,'prerequisites'):self.verify()
        self.job['steps'][13]['conclusion']='success'
        self.raw['workflow_run']['head_sha']='a'*40
        with self.assertRaisesRegex(ValueError,'provenance'):self.verify()

    def test_bad_timestamp_digest_expiry_and_ambiguous_raw(self):
        for key,value in [('created_at','2026-12-29T07:39:21Z'),('digest','sha256:'+'1'*64),('expired',True),('size_in_bytes',1)]:
            old_value=self.raw[key];self.raw[key]=value
            with self.assertRaises(ValueError):self.verify()
            self.raw[key]=old_value
        self.list.append(dict(self.raw,id=999))
        with self.assertRaisesRegex(ValueError,'ambiguous'):self.verify()

    def test_existing_final_upload_or_partial_substitution_fail(self):
        self.list=[self.partial]
        with self.assertRaisesRegex(ValueError,'Missing or ambiguous'):self.verify()
        self.list=[self.raw,dict(self.raw,name=f'widget-motif-supplement-ios-iPad-{s.SOURCE_RUN}',id=999)]
        with self.assertRaisesRegex(ValueError,'complete native artifact'):self.verify()

    def test_native_complete_upload_success_is_not_raw_seal_path(self):
        self.job['steps'][14].update(status='completed',conclusion='success')
        with self.assertRaisesRegex(ValueError,'upload did not fail'):self.verify()

    def test_source_pinned_workflow_hash(self):
        with self.assertRaisesRegex(ValueError,'workflow bytes changed'):
            s.source_receipt(self.get,workflow_check=lambda _:'0'*64)
