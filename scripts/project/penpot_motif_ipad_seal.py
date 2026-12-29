"""Re-verify exact real iPad attempt-1 preverify bytes after failed upload.

Diagnosis-only artifact is never accepted directly. Only a fresh successful
complete native replay and upload may supply the current beta atlas.
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import zipfile

from owner_artifact import extract
from penpot_records import digest, git_head
import penpot_motif_ipad_recovery as old

REPO='eugggeneee/journal'
REPO_ID=1441570981
SOURCE='074e57efe4dab65a1079990cedcba87e7d3ebc8b'
RECIPE='744fd5f66aa8bb8ac52fd06e3415e40f135c90ab'
SOURCE_RUN=52461624642
SOURCE_REV='25fdbea9ae59271156c4818534c81aa831ef59fb'
SOURCE_WORKFLOW_SHA='a0b75d689ba2a5f1b67e7bce9905171c8cf8361664f9def70d79d067ebed46ae'
SOURCE_JOB=162291794049
SOURCE_PLAN_JOB=162291663240
RAW_ID=18120975962
RAW_SIZE=60316371
RAW_SHA='sha256:c26837bd333de7840e014c44eb4463b83d53af61a3061c1ee07b5f04ce9ec126'
RAW_CREATED='2026-12-29T06:18:50Z'
RAW_NAME=old.raw_name(SOURCE_RUN)
WORKFLOW='.github/workflows/variations-beta27-ipad-seal.yml'
MODULE='scripts/project/penpot_motif_ipad_seal.py'
JOB='Seal exact iPad attempt1 native evidence'
SOURCE_STEP='Authenticate exact attempt1 and immutable raw artifact'
REPLAY_STEP='Independently verify and replay all released iPad native cases'
RECHECK_STEP='Recheck exact source receipt and output bytes'
UPLOAD_STEP='Upload one fully verified sealed iPad matrix'
STEPS=(SOURCE_STEP,REPLAY_STEP,RECHECK_STEP,UPLOAD_STEP)
RECEIPT='sealed-source-receipt.json'
FULL_SHA='25711469b4bfbad8e825ef078f4c6357e6616249a99945d618fd0057cef9c3e4'
SUPPLEMENT_SHA='0f0cb213d3cf469075b7c486c1237edc83f2ff2e9690a0b5b3a69b36b66cc40a'

def require(ok,msg):
    if not ok: raise ValueError(msg)

def api(route):
    from penpot_current_gate import api as gh_api
    return gh_api(route)

def exact_repo(row):
    return all((row.get(k) or {}).get('id')==REPO_ID and
               (row.get(k) or {}).get('full_name','').lower()==REPO
               for k in ('repository','head_repository'))

def list_exact(data,key):
    rows=data.get(key,[])
    require(type(rows) is list and data.get('total_count')==len(rows),'Incomplete artifact/job listing')
    return rows

def same_step(step,start,end):
    return (step.get('status')=='completed' and step.get('conclusion')=='success'
            and step.get('started_at')==start and step.get('completed_at')==end)

def raw_expected():
    return dict(id=RAW_ID,name=RAW_NAME,size_in_bytes=RAW_SIZE,digest=RAW_SHA,created_at=RAW_CREATED,expired=False)

def source_receipt(get=api,workflow_check=old.verified_workflow):
    # Latest rerun failure is NOT a native proof; use only the immutable
    # attempt1-specific endpoint and exact historical source job.
    latest=get(f'actions/runs/{SOURCE_RUN}')
    attempt=get(f'actions/runs/{SOURCE_RUN}/attempts/1')
    for run in (latest,attempt):
        require(run.get('id')==SOURCE_RUN and run.get('head_sha')==SOURCE_REV and
                run.get('head_branch')=='main' and run.get('path')==old.RECOVERY_WORKFLOW and
                run.get('event')=='workflow_dispatch' and exact_repo(run) and
                run.get('status')=='completed' and run.get('conclusion')=='failure',
                'Wrong immutable failed iPad recovery run')
    require(attempt.get('run_attempt')==1 and type(latest.get('run_attempt')) is int
            and latest['run_attempt']>=1,'Wrong original verification attempt')
    jobs=list_exact(get(f'actions/runs/{SOURCE_RUN}/attempts/1/jobs?per_page=100'),'jobs')
    require(len(jobs)==2 and {j.get('id') for j in jobs}=={SOURCE_PLAN_JOB,SOURCE_JOB},'Wrong exact attempt1 jobs')
    plan=next(j for j in jobs if j['id']==SOURCE_PLAN_JOB)
    job=next(j for j in jobs if j['id']==SOURCE_JOB)
    require(plan.get('name')=='plan' and plan.get('status')=='completed' and plan.get('conclusion')=='success'
            and job.get('name')==old.JOB and job.get('head_sha')==SOURCE_REV
            and job.get('status')=='completed' and job.get('conclusion')=='failure'
            and job.get('started_at')=='2026-12-29T06:11:04Z'
            and job.get('completed_at')=='2026-12-29T07:05:59Z','Wrong exact capture job')
    psteps=plan.get('steps',[])
    require(all(sum(s.get('name')==n and s.get('conclusion')=='success' for s in psteps)==1
                for n in ('Подтвердить точный опубликованный релиз и отдельный рецепт',old.CHECK_STEP)),
            'Missing successful source recipe/plan gate')
    steps=job.get('steps',[]);by={s.get('number'):s for s in steps}
    require(len(by)==len(steps) and all(by.get(i,{}).get('conclusion')=='success' and
            by[i].get('status')=='completed' for i in range(1,15)), 'Attempt1 native prerequisites incomplete')
    require(tuple(by[i]['name'] for i in range(7,15))==old.RECOVERED_STEPS[:-1],
            'Wrong exact attempt1 native step inventory')
    require(same_step(by[12],'2026-12-29T06:18:14Z','2026-12-29T06:18:41Z')
            and same_step(by[13],'2026-12-29T06:18:41Z',RAW_CREATED)
            and same_step(by[14],RAW_CREATED,'2026-12-29T06:19:20Z'),
            'Raw artifact time does not bind rendered and verified evidence')
    upload=by[15]
    require(upload.get('name')==old.UPLOAD_STEP and upload.get('started_at')=='2026-12-29T06:19:20Z'
            and ((upload.get('status')=='in_progress' and upload.get('conclusion') is None
                  and upload.get('completed_at') is None)
                 or (upload.get('status')=='completed' and upload.get('conclusion') in ('failure','cancelled'))),
            'Source complete upload did not fail as expected')
    rows=list_exact(get(f'actions/runs/{SOURCE_RUN}/artifacts?per_page=100'),'artifacts')
    require(not any(a.get('name')==f'widget-motif-supplement-ios-iPad-{SOURCE_RUN}' for a in rows),
            'A complete native artifact already exists; no raw conversion')
    matches=[a for a in rows if a.get('name')==RAW_NAME]
    require(len(matches)==1 and matches[0].get('id')==RAW_ID,'Missing or ambiguous exact raw artifact')
    raw=get(f'actions/artifacts/{RAW_ID}');expected=raw_expected()
    require(all(raw.get(k)==v and matches[0].get(k)==v for k,v in expected.items()) and
            raw.get('workflow_run')==dict(id=SOURCE_RUN,repository_id=REPO_ID,head_repository_id=REPO_ID,
                                          head_branch='main',head_sha=SOURCE_REV),
            'Wrong or expired source artifact bytes/provenance')
    workflow_sha=workflow_check(SOURCE_REV)
    require(workflow_sha==SOURCE_WORKFLOW_SHA,'Source workflow bytes changed')
    return dict(schema='journal-ipad-attempt1-preverify-source-v1',sourceRevision=SOURCE,recipeRevision=RECIPE,
                runId=SOURCE_RUN,attempt=1,jobId=SOURCE_JOB,planJobId=SOURCE_PLAN_JOB,
                workflowRevision=SOURCE_REV,workflowSha256=workflow_sha,
                rawArtifact=expected,renderCompletedAt=by[12]['completed_at'],
                rawUploadCompletedAt=by[13]['completed_at'],verifiedCompletedAt=by[14]['completed_at'],
                nativeJobConclusion='failure',completeUploadConclusion='not-success')

def inventory(folder):
    files={}
    for path in sorted(folder.rglob('*')):
        require(not path.is_symlink(),'Unsafe native evidence symlink')
        if path.is_file():files[path.relative_to(folder).as_posix()]=digest(path)
        else:require(path.is_dir(),'Unsafe native evidence record')
    return files

def strict_json(path):
    def pairs(values):
        result={}
        for k,v in values:
            require(k not in result,'Duplicate JSON key in sealed iPad proof')
            result[k]=v
        return result
    return json.loads(path.read_text(),object_pairs_hook=pairs)

def validate_manifests(folder):
    full=strict_json(folder/'manifest.json')
    cap=strict_json(folder/'supplement-manifest.json')
    require(full.get('sha')==SOURCE and full.get('captureType')=='SwiftUI-ImageRenderer'
            and len(full.get('captures',[]))==1433 and cap.get('sourceRevision')==SOURCE
            and cap.get('recipeRevision')==RECIPE and cap.get('fullCaseCount')==1433
            and cap.get('newCaseCount')==656 and cap.get('originalCaseCount')==777
            and len(cap.get('newCaptures',[]))==656 and len(cap.get('comparisonGroups',[]))==70
            and digest(folder/'manifest.json')==FULL_SHA and cap.get('fullManifestSha256')==FULL_SHA
            and digest(folder/'supplement-manifest.json')==SUPPLEMENT_SHA
            and cap['buildProof'].get('recovery')==dict(originalRunId=old.ORIGINAL_RUN,runId=SOURCE_RUN,
                                                       workflowRevision=SOURCE_REV),'Wrong independently verified released matrix')
    return cap

def run_replay(app,recipe,out,verb):
    subprocess.run([sys.executable,str(recipe/'scripts/acceptance/motif_supplement.py'),verb,
                    '--app',str(app),'--root',str(out),'--device','iPad','--recipe',RECIPE],
                   cwd=recipe,check=True)

def seal(raw,app,recipe,out,source,run,revision,replay=run_replay):
    require(not out.exists() and out.parent.is_dir(),'New exact output required')
    git_head(app,SOURCE);git_head(recipe,RECIPE)
    with zipfile.ZipFile(raw) as z:
        require(len(z.infolist())==1444 and sum(i.file_size for i in z.infolist())==60076959,
                'Wrong pinned raw ZIP footprint')
    with tempfile.TemporaryDirectory(prefix='ipad-seal-',dir=out.parent) as tmp:
        stage=Path(tmp)/'evidence'
        extract(raw,source['rawArtifact'],stage,{'iPad'})
        folder=stage/'iPad';raw_files=inventory(folder)
        require(len(raw_files)==1444 and sum(n.endswith('.png') for n in raw_files)==1433
                and not {'manifest.json','supplement-manifest.json',RECEIPT}&set(raw_files)
                and {'rows.json','motif-bundle-proof.json','showcase-manifest.json','device.txt','done.txt'}<=set(raw_files),
                'Incomplete or already-sealed raw evidence')
        replay(app,recipe,stage,'verify')
        validate_manifests(folder)
        replay(app,recipe,stage,'replay')
        validate_manifests(folder)
        after=inventory(folder)
        require(set(after)==set(raw_files)|{'manifest.json','supplement-manifest.json'} and
                all(after[n]==sha for n,sha in raw_files.items()),'Native original changed during verification')
        proof=dict(schema='journal-ipad-sealed-preverify-v1',sourceReceipt=source,runId=run,
                   workflowRevision=revision,rawFiles=raw_files,fullManifestSha256=after['manifest.json'],
                   supplementManifestSha256=after['supplement-manifest.json'])
        (folder/RECEIPT).write_text(json.dumps(proof,sort_keys=True,indent=2)+'\n')
        replay(app,recipe,stage,'replay')
        verify_sealed_folder(folder,dict(id=run,workflowRevision=revision,sourceReceipt=source))
        stage.rename(out)

def verify_sealed_folder(folder,recovery):
    path=folder/RECEIPT
    require(path.is_file() and not path.is_symlink(),'Missing explicit raw source receipt')
    p=strict_json(path)
    require(p.get('schema')=='journal-ipad-sealed-preverify-v1' and p.get('sourceReceipt')==recovery['sourceReceipt']
            and p.get('runId')==recovery['id'] and p.get('workflowRevision')==recovery['workflowRevision'],
            'Sealed iPad source/run binding differs')
    validate_manifests(folder)
    current=inventory(folder);raw=p['rawFiles']
    require(len(raw)==1444 and sum(n.endswith('.png') for n in raw)==1433
            and set(current)==set(raw)|{'manifest.json','supplement-manifest.json',RECEIPT}
            and all(current[n]==v for n,v in raw.items()) and
            current['manifest.json']==p['fullManifestSha256'] and
            current['supplement-manifest.json']==p['supplementManifestSha256'],
            'Sealed native bytes changed')
    return p

def verified_seal_workflow(revision):
    require(re.fullmatch(r'[0-9a-f]{40}',revision) is not None,'Invalid fresh seal workflow revision')
    root=Path(__file__).resolve().parents[2]
    for path in (WORKFLOW,MODULE):
        observed=old.git_file(revision,path)
        require(observed==(root/path).read_bytes(),'Unreviewed fresh seal workflow/implementation')
    return hashlib.sha256(old.git_file(revision,WORKFLOW)).hexdigest()

def validate_plan_binding(recovery):
    source=recovery.get('sourceReceipt')
    require(recovery.get('kind')=='sealed-preverify' and type(recovery.get('id')) is int
            and recovery['id']>0 and recovery['id']!=SOURCE_RUN
            and re.fullmatch(r'[0-9a-f]{40}',recovery.get('workflowRevision',''))
            and re.fullmatch(r'[0-9a-f]{64}',recovery.get('workflowSha256',''))
            and type(source) is dict and source.get('schema')=='journal-ipad-attempt1-preverify-source-v1'
            and source.get('runId')==SOURCE_RUN and source.get('attempt')==1 and source.get('jobId')==SOURCE_JOB
            and source.get('planJobId')==SOURCE_PLAN_JOB and source.get('workflowRevision')==SOURCE_REV
            and source.get('workflowSha256')==SOURCE_WORKFLOW_SHA and source.get('sourceRevision')==SOURCE
            and source.get('recipeRevision')==RECIPE and source.get('rawArtifact')==raw_expected()
            and source.get('renderCompletedAt')=='2026-12-29T06:18:41Z'
            and source.get('rawUploadCompletedAt')==RAW_CREATED
            and source.get('verifiedCompletedAt')=='2026-12-29T06:19:20Z'
            and source.get('nativeJobConclusion')=='failure' and source.get('completeUploadConclusion')=='not-success',
            'Invalid special sealed iPad source proof')
    return source

def main():
    import argparse
    from penpot_index import latest_published
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('verb',choices=('source','seal','recheck'))
    p.add_argument('--receipt',type=Path,required=True)
    for name in ('raw','app','recipe','out'):p.add_argument('--'+name,type=Path)
    a=p.parse_args()
    require(os.environ.get('GITHUB_ACTIONS')=='true' and os.environ.get('GITHUB_REF')=='refs/heads/main'
            and os.environ.get('GITHUB_REPOSITORY')==REPO,'Trusted main workflow only')
    git_head(Path(__file__).resolve().parents[2],os.environ['GITHUB_SHA'])
    require(os.environ.get('GITHUB_WORKFLOW_SHA')==os.environ.get('GITHUB_SHA'),'Wrong seal workflow checkout')
    require(latest_published('beta',api=lambda route:api(route.lstrip('/')))=='v1.1.1-beta.27','Beta27 no longer current')
    source=source_receipt()
    if a.verb=='source':
        with a.receipt.open('x') as f:json.dump(source,f,sort_keys=True)
        return
    require(strict_json(a.receipt)==source,'Source attempt or immutable artifact changed')
    run=int(os.environ['GITHUB_RUN_ID']);revision=os.environ['GITHUB_SHA']
    if a.verb=='seal':
        seal(a.raw.resolve(),a.app.resolve(),a.recipe.resolve(),a.out.resolve(),source,run,revision)
    else:
        verify_sealed_folder(a.out/'iPad',dict(id=run,workflowRevision=revision,sourceReceipt=source))

if __name__=='__main__':main()
