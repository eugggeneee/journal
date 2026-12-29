"""One exact shard-3 retry on a different native runner, after two queue cancellations.

Only the original attempt-1 shards 2 and 4 can be retained. No partial shard3
files, duplicate native capture, or weaker image/phase verification is allowed.
"""
from __future__ import annotations

import hashlib
from datetime import datetime
from pathlib import Path
import re

import penpot_motif_ios_recovery as old

REPO='eugggeneee/journal'
REPO_ID=1441570981
SOURCE_RUN=52461561697
SOURCE_REV='25fdbea9ae59271156c4818534c81aa831ef59fb'
SOURCE_WORKFLOW_SHA='73d61d98d8677ffb479425144332fd5eb4ea6295d9a6a676ef03ab765a3ff2dc'
SOURCE_PLAN_JOB=162291460920
FAILED_JOB=162291667471
CANCELLED_JOBS=(162346365247,162377275704)
RUNNER='macos-26-intel'
OLD_RUNNER='macos-15'
WORKFLOW='.github/workflows/variations-beta27-ios-shard3-alternate.yml'
MODULE='scripts/project/penpot_motif_ios_shard3.py'
CHECK_STEP='Проверить сохранённые iOS шарды 2/4 и две отмены shard 3 до запуска'
RELEASE_STEP='Подтвердить точный опубликованный релиз и отдельный рецепт'
JOB='iOS app motifs shard 3'
# These IDs and digests are the actual successful attempt-1 uploads, not cloned
# job IDs from the latest rerun. They remain immutable across the new run.
RETAINED={
    '2':dict(jobId=162291667477,id=18122307319,size=60399082,
             digest='sha256:242d932da94b45ce8f57f5e570f90b42909da6872eef49d0c5287c40bbdb329b',
             createdAt='2026-12-29T06:56:11Z',uploadStartedAt='2026-12-29T06:56:09Z',
             uploadCompletedAt='2026-12-29T06:56:11Z'),
    '4':dict(jobId=162291667449,id=18125561660,size=60688766,
             digest='sha256:35a36a4bfaeb64416b0ce964e978182da224dab147c47b642b723d5ed99911d2',
             createdAt='2026-12-29T07:40:23Z',uploadStartedAt='2026-12-29T07:40:19Z',
             uploadCompletedAt='2026-12-29T07:40:23Z'),
}


def require(ok,message):
    if not ok:raise ValueError(message)


def source_binding():
    return dict(schema='journal-beta27-ios-shard3-alternate-source-v1',id=SOURCE_RUN,
                attempt=1,latestAttempt=3,workflowRevision=SOURCE_REV,workflowSha256=SOURCE_WORKFLOW_SHA,
                planJobId=SOURCE_PLAN_JOB,failedJobId=FAILED_JOB,cancelledJobIds=list(CANCELLED_JOBS),
                originalRunner=OLD_RUNNER,retained={k:dict(v) for k,v in RETAINED.items()})


def _rows(data,key):
    rows=data.get(key,[])
    require(isinstance(rows,list) and data.get('total_count')==len(rows),'Incomplete previous recovery inventory')
    return rows


def _step(job,name,conclusion):
    rows=[s for s in job.get('steps') or [] if s.get('name')==name]
    require(len(rows)==1 and rows[0].get('conclusion')==conclusion,'Wrong previous recovery step: '+name)
    return rows[0]


def stamp(value):
    require(isinstance(value,str) and re.fullmatch(r'\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z',value),
            'Missing actual UTC upload/job timestamp')
    return datetime.fromisoformat(value.replace('Z','+00:00'))


def _job(jobs,name,job_id,conclusion,runner):
    rows=[j for j in jobs if j.get('name')==name]
    require(len(rows)==1,'Incomplete previous job: '+name)
    j=rows[0]
    require(j.get('id')==job_id and j.get('head_sha')==SOURCE_REV and j.get('status')=='completed'
            and j.get('conclusion')==conclusion and j.get('labels')==[runner],
            'Wrong actual prior job: '+name)
    return j


def source_receipt(get,workflow_check=old.verified_workflow):
    """Authenticate the actual old attempt1 successful uploads and both zero-step cancellations.

    Return only the original attempt1 jobs for later upload attribution (never
    GitHub's copied job metadata on attempts2/3). Read the exact artifact endpoint.
    """
    run=get(f'actions/runs/{SOURCE_RUN}')
    require(run.get('id')==SOURCE_RUN and run.get('head_sha')==SOURCE_REV
            and run.get('path')==old.RECOVERY_WORKFLOW and run.get('event')=='workflow_dispatch'
            and run.get('head_branch')=='main' and run.get('status')=='completed'
            and run.get('conclusion')=='failure' and run.get('run_attempt')==3
            and all((run.get(k) or {}).get('id')==REPO_ID and (run.get(k) or {}).get('full_name','').lower()==REPO
                    for k in ('repository','head_repository')),
            'Wrong prior terminal iOS recovery run')
    require(workflow_check(SOURCE_REV)==SOURCE_WORKFLOW_SHA,'Prior iOS recovery workflow differs')
    names={'plan',*(f'iOS app motifs shard {n}' for n in (2,3,4))}
    attempts=[]
    for n in (1,2,3):
        jobs=_rows(get(f'actions/runs/{SOURCE_RUN}/attempts/{n}/jobs?per_page=100'),'jobs')
        require(len(jobs)==4 and {j.get('name') for j in jobs}==names,'Unexpected prior recovery attempt jobs')
        attempts.append(jobs)
    jobs=attempts[0]
    p=_job(jobs,'plan',SOURCE_PLAN_JOB,'success','ubuntu-latest')
    for step in (RELEASE_STEP,old.CHECK_STEP):_step(p,step,'success')
    failed=_job(jobs,JOB,FAILED_JOB,'failure',OLD_RUNNER)
    _step(failed,old.CAPTURE_STEP,'failure');_step(failed,old.UPLOAD_STEP,'skipped')
    for jobs_n,job_id in zip(attempts[1:],CANCELLED_JOBS):
        cancelled=_job(jobs_n,JOB,job_id,'cancelled',OLD_RUNNER)
        require(cancelled.get('steps')==[],'Prior replacement actually executed; do not retry blindly')
        # Reused successful jobs remain unchanged as successful; only attempt1
        # proves which exact upload created the retained bytes.
        require(all(j.get('conclusion')=='success' and j.get('status')=='completed'
                    for j in jobs_n if j['name']!=JOB),'Other prior jobs did not remain successful')
    found=_rows(get(f'actions/runs/{SOURCE_RUN}/artifacts?per_page=100'),'artifacts')
    require(len(found)==2 and {a.get('id') for a in found}=={v['id'] for v in RETAINED.values()},
            'Prior run must retain exactly two artifacts, no shard3 or partial files')
    for n,expected in RETAINED.items():
        name=f'iOS app motifs shard {n}'
        j=_job(jobs,name,expected['jobId'],'success',OLD_RUNNER)
        cap=_step(j,old.CAPTURE_STEP,'success');up=_step(j,old.UPLOAD_STEP,'success')
        a=get(f"actions/artifacts/{expected['id']}")
        listed=next(x for x in found if x['id']==expected['id']);wr=a.get('workflow_run') or {}
        want=dict(id=expected['id'],name=f'app-motif-supplement-ios-shard-{n}-{SOURCE_RUN}',
                  size_in_bytes=expected['size'],digest=expected['digest'],created_at=expected['createdAt'],expired=False)
        require(all(a.get(k)==v and listed.get(k)==v for k,v in want.items())
                and wr.get('id')==SOURCE_RUN and wr.get('head_sha')==SOURCE_REV and wr.get('head_branch')=='main'
                and wr.get('repository_id')==REPO_ID==wr.get('head_repository_id')
                and up.get('started_at')==expected['uploadStartedAt'] and up.get('completed_at')==expected['uploadCompletedAt']
                and stamp(j['started_at'])<=stamp(cap['started_at'])<=stamp(cap['completed_at'])<=stamp(up['started_at'])
                <=stamp(a['created_at'])<=stamp(up['completed_at'])<=stamp(j['completed_at']),
                'Retained exact native artifact or upload attribution differs: '+n)
    return run,jobs,found,source_binding()


def reject_duplicate_dispatch(get,run_id):
    require(type(run_id) is int and run_id>0,'Missing alternate workflow run ID')
    listed=_rows(get('actions/workflows/'+Path(WORKFLOW).name+'/runs?event=workflow_dispatch&per_page=100'),
                 'workflow_runs')
    require(sum(r.get('id')==run_id for r in listed)==1,'Current alternate dispatch was not located')
    require(all(r.get('status')=='completed' and r.get('conclusion')!='success'
                for r in listed if r.get('id')!=run_id),
            'Another alternate shard3 capture is active or already succeeded')


def render_workflow(original):
    """Derive from the original immutable workflow via the reviewed three-phase generator."""
    raw=old.render_workflow(original).decode()
    raw=old.replace_once(raw,'# Only the three real fixed-date phases replace the one racy native test.',
        '# Only shard3 on the alternate Intel runner; prior attempt1 shards2/4 are retained.')
    raw=old.replace_once(raw,'name: Вариативность beta.27 · восстановление календаря iOS',
        'name: Вариативность beta.27 · только iOS shard 3 на отдельном runner')
    raw=old.replace_once(raw,'''  workflow_dispatch:
    inputs:
      app_ios_runner:
        description: Сервер портретных нативных снимков (iOS 26.2)
        type: choice
        options: [macos-26-intel, macos-15]
        default: macos-26-intel
''','  workflow_dispatch:\n')
    # Use the same concurrency group as the failed source so there cannot be
    # overlapping original and alternate recovery. Preserve the old job gate.
    raw=old.replace_once(raw,'    runs-on: ${{ inputs.app_ios_runner }}','    runs-on: '+RUNNER)
    raw=old.replace_once(raw,'      max-parallel: 2','      max-parallel: 1')
    raw=old.replace_once(raw,'        shard: ${{ fromJSON(needs.plan.outputs.shards) }}','        shard: [3]')
    raw=old.replace_once(raw,"          with open(os.environ['GITHUB_OUTPUT'],'a') as f: f.write('shards='+json.dumps([int(s) for s in shards])+'\\n')",
        "          assert set(shards)=={'2','3','4'}\n          with open(os.environ['GITHUB_OUTPUT'],'a') as f: f.write('shards=[3]\\n')")
    raw=old.replace_once(raw,"          print('Verified actual failed, unuploaded iOS app shards:',shards)\n          PY_GATE\n  app_ios:",
        "          print('Verified actual failed, unuploaded iOS app shards:',shards)\n          PY_GATE\n"+
        '''      - name: '''+CHECK_STEP+'''
        env:
          GH_TOKEN: ${{ github.token }}
        run: |
          set -euo pipefail
          python3 - <<'PY_PRIOR'
          import os,sys
          sys.path[:0]=['scripts/screenshots','repair/scripts/project']
          from app_release import api
          from penpot_motif_ios_shard3 import source_receipt,reject_duplicate_dispatch
          reject_duplicate_dispatch(api,int(os.environ['GITHUB_RUN_ID']))
          from penpot_index import latest_published
          assert latest_published('beta',api=lambda route:api(route.lstrip('/'))) == 'v1.1.1-beta.27'
          # The plan checkout is sparse/shallow. Fetch the exact source SHA and
          # compare actual immutable workflow bytes instead of assuming refs.
          import hashlib
          from penpot_motif_ios_recovery import RECOVERY_WORKFLOW
          def checked_workflow(revision):
              value=api('contents/'+RECOVERY_WORKFLOW+'?ref='+revision)
              import base64
              assert value['encoding']=='base64'
              return hashlib.sha256(base64.b64decode(value['content'])).hexdigest()
          _,_,_,receipt=source_receipt(api,checked_workflow)
          print('Retained exact attempt1 shards 2/4; only shard3 may run:',receipt)
          PY_PRIOR
  app_ios:''')
    # Existing immutable original checks still enforce iPhone17/iOS26.2,
    # independent three-phase compiled clocks, source lock, assets and PNG hashes.
    return raw.encode()


def verified_workflow(revision):
    require(re.fullmatch(r'[0-9a-f]{40}',revision) is not None,'Invalid alternate workflow revision')
    original=old.git_file(old.ORIGINAL_RECIPE,old.CAPTURE_WORKFLOW)
    observed=old.git_file(revision,WORKFLOW)
    require(observed==render_workflow(original),'Unexpected alternate workflow changes')
    old.verified_workflow(revision)  # all existing three-phase/SwiftPM helpers remain byte-bound
    reviewed=Path(__file__).resolve().parents[2]/MODULE
    require(old.git_file(revision,MODULE)==reviewed.read_bytes(),'Unreviewed alternate gate implementation')
    return hashlib.sha256(observed).hexdigest()


def validate_plan_binding(recovery,artifacts):
    alt=recovery.get('alternateShard3') or {}
    require(recovery.get('id')==SOURCE_RUN and recovery.get('attempt')==1
            and recovery.get('workflowRevision')==SOURCE_REV and recovery.get('workflowSha256')==SOURCE_WORKFLOW_SHA
            and recovery.get('sourceReceipt')==source_binding()
            and set(recovery.get('originalFailedJobs',{}))=={'2','3','4'}
            and type(alt.get('id')) is int and alt['id']>0 and alt['id']!=SOURCE_RUN
            and type(alt.get('attempt')) is int and alt['attempt']>0 and alt.get('runner')==RUNNER
            and re.fullmatch(r'[0-9a-f]{40}',alt.get('workflowRevision',''))
            and re.fullmatch(r'[0-9a-f]{64}',alt.get('workflowSha256','')),
            'Invalid exact alternate shard3 binding')
    for n,expected in RETAINED.items():
        asset=artifacts[f'portrait-{n}']
        require(all(asset.get(k)==v for k,v in expected.items()) and asset.get('run')==SOURCE_RUN
                and asset.get('workflowRevision')==SOURCE_REV and asset.get('kind')=='app'
                and asset.get('name')==f'app-motif-supplement-ios-shard-{n}-{SOURCE_RUN}',
                'Retained original iOS shard receipt changed')
    asset=artifacts['portrait-3']
    require(asset.get('run')==alt['id'] and asset.get('workflowRevision')==alt['workflowRevision']
            and asset.get('kind')=='app' and asset.get('name')==f"app-motif-supplement-ios-shard-3-{alt['id']}"
            and type(asset.get('id')) is int and asset['id']>0 and asset['id'] not in {v['id'] for v in RETAINED.values()}
            and type(asset.get('jobId')) is int and asset['jobId']>0,'Missing independently captured alternate shard3')
    return alt
