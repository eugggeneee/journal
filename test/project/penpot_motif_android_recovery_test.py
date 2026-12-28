"""One-off recovery is exact, fail closed, and never accepts fake PNG evidence."""
from copy import deepcopy
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import textwrap
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/project'))
import penpot_motif_android_recovery as r
import penpot_motif_supplement as s
import penpot_motif_supplement_gate_test as fixtures


class RecoveryRecipeTest(unittest.TestCase):
    def setUp(self):
        self.original=(ROOT/r.CAPTURE_WORKFLOW).read_bytes()
        self.workflow=(ROOT/r.RECOVERY_WORKFLOW).read_bytes()

    def test_exact_generation_and_only_two_devices(self):
        self.assertEqual(self.workflow,r.render_workflow(self.original))
        value=self.workflow.decode()
        self.assertIn('device: [pixel_6, pixel_tablet]',value)
        self.assertNotIn('  app_ios:',value);self.assertNotIn('  app_android:',value);self.assertNotIn('  apple:',value)
        self.assertEqual(value.count('git diff --cached --exit-code HEAD --'),2)
        self.assertEqual(value.count('python3 scripts/acceptance/prepare.py android'),1)
        self.assertEqual(value.count('flutter build apk --debug --no-pub --target-platform android-x64'),1)
        self.assertEqual(value.count('Restore'+'d only exact Flutter-generated Android analyzer exclusion'),2)
        self.assertIn('script: cd release-app && bash scripts/acceptance/android.sh',value)
        self.assertIn('permissions:\n  contents: read\n  actions: read\n',value)
        # Every generated shell block, including heredocs, must parse.
        lines=value.splitlines();count=0
        for i,line in enumerate(lines):
            if line.endswith('run: |'):
                base=len(line)-len(line.lstrip());body=[]
                for more in lines[i+1:]:
                    if more.strip() and len(more)-len(more.lstrip())<=base:break
                    body.append(more)
                subprocess.run(['bash','-n'],input=textwrap.dedent('\n'.join(body))+'\n',text=True,check=True)
                count+=1
        self.assertGreaterEqual(count,8)

    def test_workflow_byte_allowlist_rejects_all_unexpected_changes(self):
        rev='b'*40
        with patch.object(r,'git_file',side_effect=(self.original,self.workflow)):
            self.assertEqual(r.verified_workflow(rev),hashlib.sha256(self.workflow).hexdigest())
        for changed in (self.workflow+b'\n# unexpected\n',self.workflow.replace(b'--no-pub --target-platform',b'--target-platform'),self.workflow.replace(b'contents: read',b'contents: write'),self.workflow.replace(b'936',b'935')):
            with self.subTest(),patch.object(r,'git_file',side_effect=(self.original,changed)),self.assertRaisesRegex(ValueError,'Unexpected recovery workflow'):
                r.verified_workflow(rev)
        with self.assertRaises(ValueError):r.render_workflow(self.original.replace(b'  android_motifs:',b'  different:'))

    def test_restore_only_observed_flutter_generated_exact_bytes(self):
        with tempfile.TemporaryDirectory() as tmp:
            path=Path(tmp);p=path/'analysis_options.yaml';other=path/'pubspec.lock'
            original=b'analyzer:\n  exclude:\n    - build/**\n';generated=original+b'    - android/**\n'
            def git(*args):return subprocess.check_output(['git',*args],cwd=path)
            git('init','-q');p.write_bytes(original);other.write_bytes(b'locked\n');git('add','.');git('-c','user.name=Test','-c','user.email=test@example.invalid','commit','-qm','fixture')
            command=textwrap.dedent(r.NORMALIZE)+'git diff --cached --exit-code HEAD --\ngit diff --exit-code HEAD --\n'
            def run():return subprocess.run(['bash','-euo','pipefail','-c',command],cwd=path,capture_output=True)
            for initial in (original,generated):
                p.write_bytes(initial);self.assertEqual(run().returncode,0);self.assertEqual(p.read_bytes(),original);self.assertEqual(git('status','--porcelain'),b'')
            for modified in (original+b'    - ios/**\n',generated+b'# arbitrary\n',original.replace(b'build',b'assets')):
                p.write_bytes(modified);self.assertNotEqual(run().returncode,0);self.assertEqual(p.read_bytes(),modified)
            p.write_bytes(generated);other.write_bytes(b'changed\n');self.assertNotEqual(run().returncode,0);self.assertEqual(other.read_bytes(),b'changed\n')
            other.write_bytes(b'locked\n');p.write_bytes(generated);git('add','analysis_options.yaml');self.assertNotEqual(run().returncode,0)
            git('reset','--hard','-q','HEAD');p.unlink();p.symlink_to(other);self.assertNotEqual(run().returncode,0);self.assertTrue(p.is_symlink())


class RecoveryGateTest(unittest.TestCase):
    def setUp(self):
        fixture=fixtures.CaptureGateTest();fixture.setUp()
        self.rid=r.ORIGINAL_RUN;self.recipe=r.ORIGINAL_RECIPE;self.repair_id=self.rid+1;self.revision='b'*40
        self.orig=deepcopy(fixture.run);self.orig.update(id=self.rid,head_sha=self.recipe,conclusion='failure')
        self.repair=deepcopy(self.orig);self.repair.update(id=self.repair_id,head_sha=self.revision,path=r.RECOVERY_WORKFLOW,conclusion='success',run_attempt=1)
        self.original_jobs=deepcopy(fixture.jobs)
        self.repair_jobs=[deepcopy(self.original_jobs[0])];self.repair_jobs[0]['id']=4000
        self.original_assets=[];self.repair_assets=[]
        for i,a in enumerate(fixture.artifacts):
            a=deepcopy(a)
            target=next((d for d in r.ANDROID_WIDGETS if a['name']==f'widget-motif-supplement-android-{d}-123'),None)
            if target:
                name=f'Android motifs ({target})'
                job=next(j for j in self.original_jobs if j['name']==name)
                job.update(conclusion='failure',steps=[dict(name=r.PREPARE_STEP,conclusion='failure'),dict(name=r.VERIFY_STEP,conclusion='skipped'),dict(name=r.UPLOAD_STEP,conclusion='skipped')])
                self.repair_jobs.append(dict(name=name,id=4100+i,status='completed',conclusion='success',steps=[dict(name=x,conclusion='success') for x in r.RECOVERED_STEPS]))
                a['id']+=3000;a['name']=a['name'].removesuffix('-123')+'-'+str(self.repair_id);a['workflow_run'].update(id=self.repair_id,head_sha=self.revision);self.repair_assets.append(a)
            else:
                a['name']=a['name'].removesuffix('-123')+'-'+str(self.rid);a['workflow_run'].update(id=self.rid,head_sha=self.recipe);self.original_assets.append(a)
        for j in self.original_jobs+self.repair_jobs:
            j.update(started_at='2026-12-28T09:30:00Z',completed_at='2026-12-28T10:01:00Z')
            for step in j['steps']:step.update(started_at='2026-12-28T09:59:50Z',completed_at='2026-12-28T10:00:10Z')

    def api(self,route):
        for run,jobs,assets in ((self.orig,self.original_jobs,self.original_assets),(self.repair,self.repair_jobs,self.repair_assets)):
            prefix=f'actions/runs/{run["id"]}'
            if route==prefix:return deepcopy(run)
            if route.startswith(prefix+'/jobs?'):return dict(total_count=len(jobs),jobs=deepcopy(jobs))
            if route.startswith(prefix+'/artifacts?'):return dict(total_count=len(assets),artifacts=deepcopy(assets))
        if route.startswith('actions/artifacts/'):
            return deepcopy(next(a for a in self.original_assets+self.repair_assets if a['id']==int(route.rsplit('/',1)[1])))
        raise AssertionError(route)

    def check(self,*,rid=None,repair=True):
        with patch.object(s,'api',side_effect=self.api),patch.object(s.baseline_gate,'api',side_effect=self.api),patch.object(r,'verified_workflow',return_value='f'*64):
            return s.capture_receipts(self.rid if rid is None else rid,self.repair_id if repair else None)

    def test_explicit_recovery_preserves_twelve_artifacts_and_exact_two_new(self):
        original,art=self.check()
        self.assertEqual(len(self.original_jobs),15);self.assertEqual(len(self.repair_jobs),3);self.assertEqual(len(art),14)
        self.assertEqual(original['recipe'],self.recipe);self.assertEqual(original['conclusion'],'failure')
        self.assertEqual(original['androidRecovery']['workflowRevision'],self.revision)
        self.assertEqual(set(original['androidRecovery']['originalFailedJobs']),set(r.ANDROID_WIDGETS))
        self.assertEqual({row['id'] for key,row in art.items() if key not in r.ANDROID_WIDGETS},{a['id'] for a in self.original_assets})
        self.assertEqual({row['id'] for key,row in art.items() if key in r.ANDROID_WIDGETS},{a['id'] for a in self.repair_assets})
        for key,row in art.items():
            recovered=key in r.ANDROID_WIDGETS
            self.assertEqual(row['run'],self.repair_id if recovered else self.rid)
            self.assertEqual(row['workflowRevision'],self.revision if recovered else self.recipe)
            self.assertEqual(row['createdAt'],'2026-12-28T10:00:00Z')
        with self.assertRaises(ValueError):self.check(repair=False)

    def test_original_must_be_exact_completed_and_only_two_prebuild_failures(self):
        mutations=[(self.orig,'head_sha','c'*40),(self.orig,'path',r.RECOVERY_WORKFLOW),(self.orig,'status','in_progress'),(self.orig,'conclusion','cancelled'),(self.orig,'conclusion','success')]
        for obj,key,value in mutations:
            with self.subTest(key=key,value=value):
                before=obj[key];obj[key]=value
                with self.assertRaises(ValueError):self.check()
                obj[key]=before
        apple=next(j for j in self.original_jobs if '(iPad)' in j['name']);apple['conclusion']='cancelled'
        with self.assertRaisesRegex(ValueError,'Unsuccessful job'):self.check()
        apple['conclusion']='success'
        android=next(j for j in self.original_jobs if '(pixel_6)' in j['name']);android['steps'][0]['conclusion']='success'
        with self.assertRaisesRegex(ValueError,'two observed pre-build failures'):self.check()
        android['steps'][0]['conclusion']='failure'
        self.original_jobs.append(dict(name='unexpected'))
        with self.assertRaises(ValueError):self.check()

    def test_recovery_must_be_exact_successful_and_only_two_native_jobs(self):
        for key,value in (('status','queued'),('conclusion','failure'),('path',r.CAPTURE_WORKFLOW),('head_branch','other'),('head_sha','invalid')):
            with self.subTest(key=key,value=value):
                before=self.repair[key];self.repair[key]=value
                with self.assertRaises(ValueError):self.check()
                self.repair[key]=before
        self.repair_jobs[-1]['steps'][-1]['conclusion']='skipped'
        with self.assertRaisesRegex(ValueError,'Required step'):self.check()
        self.repair_jobs[-1]['steps'][-1]['conclusion']='success';self.repair_jobs.append(dict(name='unexpected'))
        with self.assertRaisesRegex(ValueError,'only run its plan'):self.check()

    def test_wrong_recipe_run_profile_expiry_duplicate_and_stale_upload_rejected(self):
        a=self.repair_assets[0]
        for key,value in (('head_sha',self.recipe),('id',self.rid),('repository_id',999)):
            with self.subTest(key=key):
                before=a['workflow_run'][key];a['workflow_run'][key]=value
                with self.assertRaises(ValueError):self.check()
                a['workflow_run'][key]=before
        for key,value in (('expired',True),('digest','invalid'),('name','wrong-profile'),('created_at','2026-12-28T09:30:00Z')):
            with self.subTest(key=key):
                before=a[key];a[key]=value
                with self.assertRaises(ValueError):self.check()
                a[key]=before
        duplicate=deepcopy(a);duplicate['id']=9999;self.repair_assets.append(duplicate)
        with self.assertRaisesRegex(ValueError,'Ambiguous same-name'):self.check()
        self.repair_assets.pop()
        self.original_assets.append(deepcopy(a));self.original_assets[-1]['name']=f'widget-motif-supplement-android-pixel_6-{self.rid}'
        with self.assertRaisesRegex(ValueError,'two observed pre-build failures'):self.check()

    def test_plan_recheck_binds_recovery_revision_ancestry_and_explicit_run(self):
        captured=self.check();base='c'*40
        with patch.dict(os.environ,{'GITHUB_REPOSITORY':s.REPO}),patch.object(s,'normalized_release',return_value={'release':'test-only'}),patch.object(s,'capture_receipts',return_value=captured),patch.object(s.subprocess,'run') as ancestry:
            data=s.plan(self.rid,base,self.repair_id)
        checked=[c.args[0][3] for c in ancestry.call_args_list]
        self.assertEqual(checked,[self.recipe,base,s.SOURCE,self.revision])
        with tempfile.TemporaryDirectory() as tmp:
            p=Path(tmp)/'plan.json';p.write_text(json.dumps(data))
            with patch.object(s,'plan',return_value=data) as replay:
                self.assertEqual(s.live_plan(p),data);replay.assert_called_once_with(self.rid,base,self.repair_id)
            tampered=deepcopy(data);tampered['artifacts']['pixel_6']['id']+=1;p.write_text(json.dumps(tampered))
            with patch.object(s,'plan',return_value=data),self.assertRaisesRegex(ValueError,'receipts changed'):
                s.live_plan(p)

    def test_actual_native_binding_cannot_be_substituted(self):
        original,_=self.check();data=dict(captureRun=original)
        binding=r.expected_native_binding(original['androidRecovery'])
        for d in r.ANDROID_WIDGETS:s._check_native_binding(data,d,dict(recovery=binding))
        s._check_native_binding(data,'iPhone',{})
        for d,receipt in (('iPhone',dict(recovery=binding)),('pixel_6',{}),('pixel_tablet',dict(recovery=dict(binding,runId=self.rid))),('pixel_6',dict(recovery=dict(binding,workflowRevision=self.recipe)))):
            with self.subTest(d=d,receipt=receipt),self.assertRaises(ValueError):s._check_native_binding(data,d,receipt)


if __name__=='__main__':unittest.main()
