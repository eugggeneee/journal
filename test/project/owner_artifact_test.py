"""Reject incorrect or untrusted owner-handoff artifacts and unsafe ZIP contents."""
import hashlib
from pathlib import Path
import sys
import tempfile
import unittest
import zipfile

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/project'))
import owner_artifact as guard


class HandoffTest(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)
        self.repo='example/journal';self.run=18;self.workflow='.github/workflows/screenshots.yml'
        self.sha='a'*40;self.digest='sha256:'+'1'*64
        self.event=dict(id=self.run,path=self.workflow,status='completed',conclusion='success',head_sha=self.sha,
                        repository=dict(full_name=self.repo,id=1),head_repository=dict(full_name=self.repo,id=1))
        self.artifact=dict(id=19,name='handoff',expired=False,digest=self.digest,size_in_bytes=10,created_at='2026-01-01T10:02:00Z')
        self.jobs=[dict(name='publish',status='completed',conclusion='success',started_at='2026-01-01T10:00:00Z',completed_at='2026-01-01T10:04:00Z',
                        steps=[dict(name='upload',conclusion='success',started_at='2026-01-01T10:01:00Z',completed_at='2026-01-01T10:03:00Z')])]
        self.actual={**self.artifact,'workflow_run':dict(id=self.run,head_sha=self.sha,repository_id=1,head_repository_id=1)}

    def get(self, route):
        if route=='actions/runs/18':return self.event
        if route=='actions/runs/18/artifacts?per_page=100':return dict(total_count=1,artifacts=[self.artifact])
        if route=='actions/artifacts/19':return self.actual
        if route=='actions/runs/18/jobs?filter=latest&per_page=100':return dict(total_count=len(self.jobs),jobs=self.jobs)
        raise AssertionError(route)

    def receipt(self):return guard.run_receipt(self.get,self.repo,self.run,self.workflow,'handoff','publish','upload')

    def test_exact_run_artifact_identity(self):
        self.assertEqual(self.receipt(),(self.event,self.actual))
        for field,value in [('status','in_progress'),('conclusion','failure'),('path','other.yml')]:
            old=self.event[field];self.event[field]=value
            with self.assertRaises(ValueError):self.receipt()
            self.event[field]=old
        self.actual['workflow_run']['head_repository_id']=2
        with self.assertRaises(ValueError):self.receipt()

    def test_artifact_must_belong_to_successful_latest_upload_window(self):
        self.actual['created_at']=self.artifact['created_at']='2026-01-01T09:59:00Z'
        with self.assertRaises(ValueError):self.receipt()
        self.actual['created_at']=self.artifact['created_at']='2026-01-01T10:02:00Z'
        self.jobs[0]['steps'][0]['conclusion']='skipped'
        with self.assertRaises(ValueError):self.receipt()

    def test_artifact_replacement_and_expiry(self):
        for field,value in [('digest','sha256:'+'2'*64),('expired',True),('size_in_bytes',0)]:
            original=self.actual[field];self.actual[field]=value
            with self.assertRaises(ValueError):self.receipt()
            self.actual[field]=original
        self.actual['expired']=self.artifact['expired']=True
        with self.assertRaises(ValueError):self.receipt()

    def zip(self, name, entries):
        p=self.root/(name+'.zip')
        with zipfile.ZipFile(p,'w') as archive:
            for k,v in entries:archive.writestr(k,v)
        return p,dict(size_in_bytes=p.stat().st_size,digest='sha256:'+hashlib.sha256(p.read_bytes()).hexdigest())

    def test_streamed_exact_archive_and_hash(self):
        p,r=self.zip('good',[('originals/frame.png',b'png'),('handoff.json',b'{}')])
        out=self.root/'safe';guard.extract(p,r,out,{'originals'},{'handoff.json'})
        self.assertEqual((out/'originals/frame.png').read_bytes(),b'png')
        with self.assertRaises(ValueError):guard.extract(p,{**r,'digest':'sha256:'+'0'*64},self.root/'bad',{'originals'},{'handoff.json'})

    def test_traversal_links_and_extra_roots_refused(self):
        link=zipfile.ZipInfo('originals/link');link.create_system=3;link.external_attr=0o120777<<16
        for i,k in enumerate(('../escape','originals/../escape','originals/./file','other/file',link)):
            p,r=self.zip(str(i),[('originals/valid',b'yes'),('handoff.json',b'{}'),(k,b'oops')])
            with self.subTest(k=k),self.assertRaises(ValueError):guard.extract(p,r,self.root/f'x{i}',{'originals'},{'handoff.json'})
            self.assertFalse((self.root/'escape').exists())


if __name__=='__main__':unittest.main()
