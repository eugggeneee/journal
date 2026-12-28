"""Fail-closed machine proof gates; mocked GitHub responses are test-only."""
from copy import deepcopy
import hashlib
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'scripts/project'))
import penpot_motif_supplement as s


class CaptureGateTest(unittest.TestCase):
    def setUp(self):
        self.rid=123;self.recipe='a'*40;self.repo=dict(full_name=s.REPO,id=77)
        self.run=dict(id=self.rid,head_sha=self.recipe,head_branch='main',path=s.CAPTURE_WORKFLOW,event='workflow_dispatch',status='completed',conclusion='success',run_attempt=2,repository=self.repo,head_repository=self.repo,html_url='https://github.com/'+s.REPO+'/actions/runs/123')
        self.jobs=[];self.artifacts=[];self.add_job('plan',['Подтвердить точный опубликованный релиз и отдельный рецепт'])
        for d in s.DEVICES:
            apple=d in ('iPhone','iPad')
            job=f'Exact released Apple motif supplement ({d})' if apple else f'Android motifs ({d})'
            steps=['Verify entire exact released matrix plus all distinct native choices','Preserve complete verified exact supplemental native evidence'] if apple else ['Verify native appearance, meaning, host proof and every motif choice','Preserve verified native motif supplement']
            self.add_job(job,steps);self.add_artifact(f'widget-motif-supplement-{"ios" if apple else "android"}-{d}-123')
        for n in s.SHARDS:
            for ios in (True,False):
                steps=['Снять реальные состояния Journal на iPhone и независимо запечатать шард','Сохранить только полный верифицированный iOS шард'] if ios else ['Снять реальные состояния Journal на Pixel 10','Проверить точный состав, содержание и ключ шардов','Сохранить только полный верифицированный Android шард']
                self.add_job(f'{"iOS" if ios else "Android"} app motifs shard {n}',steps);self.add_artifact(f'app-motif-supplement-{"ios" if ios else "android"}-shard-{n}-123')
    def add_job(self,name,steps):self.jobs.append(dict(name=name,id=1000+len(self.jobs),status='completed',conclusion='success',steps=[dict(name=x,conclusion='success') for x in steps]))
    def add_artifact(self,name):
        self.artifacts.append(dict(name=name,id=2000+len(self.artifacts),digest='sha256:'+'1'*64,size_in_bytes=100,created_at='2026-12-28T10:00:00Z',expired=False,workflow_run=dict(id=self.rid,head_sha=self.recipe,head_branch='main',repository_id=77,head_repository_id=77)))
    def api(self,route):
        if route==f'actions/runs/{self.rid}':return deepcopy(self.run)
        if '/jobs?' in route:return dict(total_count=len(self.jobs),jobs=deepcopy(self.jobs))
        if '/artifacts?' in route:return dict(total_count=len(self.artifacts),artifacts=deepcopy(self.artifacts))
        if route.startswith('actions/artifacts/'):return deepcopy(next(a for a in self.artifacts if a['id']==int(route.rsplit('/',1)[1])))
        raise AssertionError(route)
    def gate(self):
        with patch.object(s,'api',side_effect=self.api),patch.object(s.baseline_gate,'api',side_effect=self.api):return s.capture_receipts(self.rid)
    def test_exact_fourteen_artifacts(self):
        run,art=self.gate();self.assertEqual(run['recipe'],self.recipe);self.assertEqual(run['attempt'],2);self.assertEqual(len(art),14)
    def test_partial_failed_job_or_wrong_recipe_rejected(self):
        self.jobs[-1]['steps'][-1]['conclusion']='skipped'
        with self.assertRaisesRegex(ValueError,'Required step'):self.gate()
        self.jobs[-1]['steps'][-1]['conclusion']='success';self.artifacts[0]['workflow_run']['head_sha']='b'*40
        with self.assertRaisesRegex(ValueError,'Wrong recipe/artifact source'):self.gate()
    def test_expired_latest_never_falls_back_to_old(self):
        late=deepcopy(self.artifacts[0]);late.update(id=9999,created_at='2026-12-28T11:00:00Z',expired=True);self.artifacts.append(late)
        with self.assertRaisesRegex(ValueError,'Wrong recipe/artifact source'):self.gate()
    def test_wrong_public_workflow_or_fork_rejected(self):
        self.run['path']='.github/workflows/release.yml'
        with self.assertRaises(ValueError):self.gate()
        self.run['path']=s.CAPTURE_WORKFLOW;self.run['head_repository']=dict(full_name='different/repo',id=99)
        with self.assertRaises(ValueError):self.gate()


class ExtractTest(unittest.TestCase):
    def test_safe_profile_archive_and_unsafe_paths(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp=Path(tmp);z=tmp/'valid.zip'
            with zipfile.ZipFile(z,'w') as f:f.writestr('ios/portrait/capture.json','{}');f.writestr('ios/portrait/light/test.png',b'test only')
            s.extract_app(z,tmp/'valid','portrait');self.assertTrue((tmp/'valid/ios/portrait/capture.json').is_file())
            for i,path in enumerate(('ios/portrait/../../escape','/ios/portrait/capture.json','android/portrait/capture.json','ios/portrait\\file')):
                z=tmp/f'bad{i}.zip'
                with zipfile.ZipFile(z,'w') as f:f.writestr('ios/portrait/capture.json','{}');f.writestr(path,b'synthetic')
                with self.assertRaises(ValueError):s.extract_app(z,tmp/f'bad{i}','portrait')

if __name__=='__main__':unittest.main()
