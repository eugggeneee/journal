"""One final serial cross-pool dispatch, with native work at most once.

Only the original attempt-1 shards 2 and 4 can be retained. No partial shard3
files, duplicate native capture, or weaker image/phase verification is allowed.
"""
from __future__ import annotations

import base64
import hashlib
from datetime import datetime
from pathlib import Path
import re

import penpot_motif_ios_recovery as old

REPO='eugggeneee/journal'
REPO_ID=1441570981
OWNER_ID=139226682
SOURCE_RUN=52461561697
SOURCE_REV='25fdbea9ae59271156c4818534c81aa831ef59fb'
SOURCE_WORKFLOW_SHA='73d61d98d8677ffb479425144332fd5eb4ea6295d9a6a676ef03ab765a3ff2dc'
SOURCE_PLAN_JOB=162291460920
FAILED_JOB=162291667471
CANCELLED_JOBS=(162346365247,162377275704)
RUNNER='macos-15'
FALLBACK_RUNNER='macos-26-intel'
ARM_RUNNER='macos-26'
INTEL_RUN=52493742782
INTEL_REV='a45f3c3d041a5e63aa23d9b32b283552d21ce34a'
INTEL_WORKFLOW_SHA='25f16048ed24fdd4a73488c75dcff92b479b3df5efd885ff7472d1a0635e50da'
INTEL_JOB=162398356868
INTEL_PLAN=162398132286
INTEL_RUNNER='macos-26-intel'
ARM_CANCEL_RUN=52516117461
ARM_CANCEL_REV='3472d5de0142e944e1862538dd4c7e8b0efbc052'
ARM_CANCEL_WORKFLOW_SHA='d67983ecf4fc9737a3af1b60255bfff5a81c2859c1086217150c05001ee11aed'
ARM_CANCEL_PLAN=162473637274
ARM_CANCEL_JOB=162473855225
ARM_LAST_RUN=52552483564
ARM_LAST_REV='9b312a01cee23d2a96543800fa42aa28742c9625'
ARM_LAST_WORKFLOW_SHA='f604c07a3a717fe3547369313a57c39e282efe065131163c35ad750c2cd73d17'
ARM_LAST_PLAN=162598175266
ARM_LAST_JOB=162598510780
INTEL_PREFLIGHT_RUN=52565993745
INTEL_PREFLIGHT_REV='b759fb13d0a1e40a348b4aaf1e780f0e967ab6df'
INTEL_PREFLIGHT_WORKFLOW_SHA='56f0da7ec74c95fa4ffc31854992f5c4b6b5829bd4e759bc0916bbd40d66ce2e'
INTEL_PREFLIGHT_PLAN=162645305291
INTEL_PREFLIGHT_JOB=162645800596
INTEL_PREFLIGHT_RUNNER_ID=1000006549
INTEL_DIRECT_SHA='a96c89ab3c0930861f7207fdd958eb8855552bf3b92c23b556952751eaa76b98'
ARM_VM_RETRY_SHA='ebdec8a00a9fa534886950e1f3febcbca219123402bc3f77d7cff5a65861ad4a'
VM_RETRY='scripts/screenshots/app_ios_vm_retry.py'
INTEL_DIRECT='scripts/screenshots/app_ios_intel_direct.py'
CROSSPOOL='scripts/screenshots/app_ios_crosspool.py'
OLD_RUNNER='macos-15'
WORKFLOW='.github/workflows/variations-beta27-ios-shard3-alternate.yml'
MODULE='scripts/project/penpot_motif_ios_shard3.py'
CHECK_STEP='Проверить сохранённые iOS шарды 2/4 и две отмены shard 3 до запуска'
RELEASE_STEP='Подтвердить точный опубликованный релиз и отдельный рецепт'
JOB='iOS app motifs shard 3'
FALLBACK_GATE='Authorize exact unassigned ARM fallback'
FALLBACK_STEP='Verify no native runner or evidence before Intel fallback'
FALLBACK_JOB='iOS app motifs shard 3 (Intel fallback)'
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
    return dict(schema='journal-beta27-ios-shard3-alternate-source-v4',id=SOURCE_RUN,
                attempt=1,latestAttempt=3,workflowRevision=SOURCE_REV,workflowSha256=SOURCE_WORKFLOW_SHA,
                planJobId=SOURCE_PLAN_JOB,failedJobId=FAILED_JOB,cancelledJobIds=list(CANCELLED_JOBS),
                originalRunner=OLD_RUNNER,intelFailure=intel_binding(),armUnassigned=arm_binding(),armUnassignedFinal=arm_last_binding(),intelPreflightFailure=intel_preflight_binding(),retained={k:dict(v) for k,v in RETAINED.items()})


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


def intel_binding():
    return dict(id=INTEL_RUN,attempt=1,workflowRevision=INTEL_REV,workflowSha256=INTEL_WORKFLOW_SHA,
                planJobId=INTEL_PLAN,failedJobId=INTEL_JOB,runner=INTEL_RUNNER,
                captureStartedAt='2026-12-29T09:46:56Z',captureCompletedAt='2026-12-29T10:47:35Z',
                conclusion='failure',artifactCount=0)


def intel_workflow_digest(get):
    data=get('contents/'+WORKFLOW+'?ref='+INTEL_REV)
    require(data.get('encoding')=='base64','Missing immutable Intel workflow bytes')
    return hashlib.sha256(base64.b64decode(data['content'])).hexdigest()


def intel_receipt(get,workflow_check=intel_workflow_digest):
    root=f'actions/runs/{INTEL_RUN}'
    run=get(root)
    require(run.get('id')==INTEL_RUN and run.get('head_sha')==INTEL_REV
            and run.get('path')==WORKFLOW and run.get('event')=='workflow_dispatch'
            and run.get('head_branch')=='main' and run.get('status')=='completed'
            and run.get('conclusion')=='failure' and run.get('run_attempt')==1
            and all((run.get(k) or {}).get('id')==REPO_ID and
                    (run.get(k) or {}).get('full_name','').lower()==REPO
                    for k in ('repository','head_repository')),
            'Wrong terminal Intel shard3 run')
    require(workflow_check(get)==INTEL_WORKFLOW_SHA,'Previous Intel workflow differs')
    jobs=_rows(get(root+'/attempts/1/jobs?per_page=100'),'jobs')
    require(len(jobs)==2 and {j.get('name') for j in jobs}=={'plan',JOB},
            'Unexpected Intel alternate jobs')
    for name,jid,conclusion,runner in (('plan',INTEL_PLAN,'success','ubuntu-latest'),
                                       (JOB,INTEL_JOB,'failure',INTEL_RUNNER)):
        j=next(j for j in jobs if j['name']==name)
        require(j.get('id')==jid and j.get('head_sha')==INTEL_REV and
                j.get('status')=='completed' and j.get('conclusion')==conclusion
                and j.get('labels')==[runner], 'Wrong exact Intel job: '+name)
        if name=='plan':
            _step(j,RELEASE_STEP,'success');_step(j,CHECK_STEP,'success')
        else:
            cap=_step(j,old.CAPTURE_STEP,'failure');_step(j,old.UPLOAD_STEP,'skipped')
            expected=intel_binding()
            require(cap.get('started_at')==expected['captureStartedAt'] and
                    cap.get('completed_at')==expected['captureCompletedAt'],
                    'Wrong exact Intel failed capture interval')
    require(not _rows(get(root+'/artifacts?per_page=100'),'artifacts'),
            'Intel alternate unexpectedly contains evidence; do not retry')
    return intel_binding()


def arm_binding():
    return dict(id=ARM_CANCEL_RUN,attempt=1,workflowRevision=ARM_CANCEL_REV,
                workflowSha256=ARM_CANCEL_WORKFLOW_SHA,vmRetrySha256=ARM_VM_RETRY_SHA,
                planJobId=ARM_CANCEL_PLAN,cancelledJobId=ARM_CANCEL_JOB,runnerLabel=ARM_RUNNER,
                runnerId=0,runnerName='',runnerGroupId=0,runnerGroupName='',
                planStartedAt='2026-12-29T12:01:21Z',planCompletedAt='2026-12-29T12:01:37Z',
                jobStartedAt='2026-12-29T12:01:37Z',jobCompletedAt='2026-12-29T12:16:39Z',
                runConclusion='failure',jobConclusion='cancelled',stepCount=0,artifactCount=0)


def arm_last_binding():
    return dict(id=ARM_LAST_RUN,attempt=1,workflowRevision=ARM_LAST_REV,
                workflowSha256=ARM_LAST_WORKFLOW_SHA,vmRetrySha256=ARM_VM_RETRY_SHA,
                planJobId=ARM_LAST_PLAN,cancelledJobId=ARM_LAST_JOB,runnerLabel=ARM_RUNNER,
                runnerId=0,runnerName='',runnerGroupId=0,runnerGroupName='',
                planStartedAt='2026-12-29T15:27:57Z',planCompletedAt='2026-12-29T15:28:21Z',
                jobStartedAt='2026-12-29T15:28:21Z',jobCompletedAt='2026-12-29T15:43:23Z',
                runConclusion='failure',jobConclusion='cancelled',stepCount=0,artifactCount=0)


def arm_workflow_digest(get,revision=ARM_CANCEL_REV):
    def previous_file(path):
        data=get('contents/'+path+'?ref='+revision)
        require(data.get('encoding')=='base64','Missing immutable cancelled ARM source bytes')
        return hashlib.sha256(base64.b64decode(data['content'])).hexdigest()
    require(previous_file(VM_RETRY)==ARM_VM_RETRY_SHA,'Previous ARM native VM guard differs')
    return previous_file(WORKFLOW)


def arm_last_workflow_digest(get):
    return arm_workflow_digest(get,ARM_LAST_REV)


def arm_cancellation_receipt(get,workflow_check=arm_workflow_digest,*,last=False):
    """Prove the previous ARM job was never assigned a runner, not a native failure."""
    expected=arm_last_binding() if last else arm_binding()
    root=f"actions/runs/{expected['id']}"
    run=get(root)
    require(run.get('id')==expected['id'] and run.get('head_sha')==expected['workflowRevision']
            and run.get('path')==WORKFLOW and run.get('event')=='workflow_dispatch'
            and run.get('head_branch')=='main' and run.get('status')=='completed'
            and run.get('conclusion')=='failure' and run.get('run_attempt')==1
            and all((run.get(k) or {}).get('id')==REPO_ID and
                    (run.get(k) or {}).get('full_name','').lower()==REPO
                    for k in ('repository','head_repository')),
            'Wrong terminal unassigned ARM shard3 run')
    require(workflow_check(get)==expected['workflowSha256'],'Previous ARM workflow differs')
    jobs=_rows(get(root+'/attempts/1/jobs?per_page=100'),'jobs')
    require(len(jobs)==2 and {j.get('name') for j in jobs}=={'plan',JOB},
            'Unexpected previous ARM jobs')
    for name,jid,conclusion,runner,start,end in (
        ('plan',expected['planJobId'],'success','ubuntu-latest',expected['planStartedAt'],expected['planCompletedAt']),
        (JOB,expected['cancelledJobId'],'cancelled',ARM_RUNNER,expected['jobStartedAt'],expected['jobCompletedAt'])):
        j=next(j for j in jobs if j['name']==name)
        require(j.get('id')==jid and j.get('head_sha')==expected['workflowRevision']
                and j.get('status')=='completed' and j.get('conclusion')==conclusion
                and j.get('labels')==[runner] and j.get('started_at')==start and j.get('completed_at')==end,
                'Wrong exact previous ARM job: '+name)
        if name=='plan':
            for step in (RELEASE_STEP,old.CHECK_STEP,CHECK_STEP):_step(j,step,'success')
        else:
            require(j.get('steps')==[] and j.get('runner_id')==0 and j.get('runner_name')==''
                    and j.get('runner_group_id')==0 and j.get('runner_group_name')=='',
                    'Previous ARM job had an assigned runner or executed steps; no new dispatch')
    require(not _rows(get(root+'/artifacts?per_page=100'),'artifacts'),
            'Previous ARM run unexpectedly contains evidence; no new dispatch')
    return expected


def intel_preflight_binding():
    return dict(id=INTEL_PREFLIGHT_RUN,attempt=1,workflowRevision=INTEL_PREFLIGHT_REV,
                workflowSha256=INTEL_PREFLIGHT_WORKFLOW_SHA,directHelperSha256=INTEL_DIRECT_SHA,
                planJobId=INTEL_PREFLIGHT_PLAN,failedJobId=INTEL_PREFLIGHT_JOB,runner=INTEL_RUNNER,
                runnerId=INTEL_PREFLIGHT_RUNNER_ID,runnerName='GitHub Actions 1000006549',
                planStartedAt='2026-12-29T16:39:56Z',planCompletedAt='2026-12-29T16:40:22Z',
                jobStartedAt='2026-12-29T16:40:33Z',jobCompletedAt='2026-12-29T16:45:59Z',
                captureStartedAt='2026-12-29T16:44:36Z',captureCompletedAt='2026-12-29T16:45:37Z',
                conclusion='failure',artifactCount=0)


def intel_preflight_workflow(get):
    def previous_file(path):
        data=get('contents/'+path+'?ref='+INTEL_PREFLIGHT_REV)
        require(data.get('encoding')=='base64','Missing immutable preflight source bytes')
        return hashlib.sha256(base64.b64decode(data['content'])).hexdigest()
    require(previous_file(INTEL_DIRECT)==INTEL_DIRECT_SHA,'Previous Intel direct helper differs')
    return previous_file(WORKFLOW)


def intel_preflight_receipt(get,workflow_check=intel_preflight_workflow):
    expected=intel_preflight_binding();root=f'actions/runs/{INTEL_PREFLIGHT_RUN}'
    run=get(root)
    require(run.get('id')==INTEL_PREFLIGHT_RUN and run.get('head_sha')==INTEL_PREFLIGHT_REV
            and run.get('path')==WORKFLOW and run.get('event')=='workflow_dispatch'
            and run.get('head_branch')=='main' and run.get('status')=='completed'
            and run.get('conclusion')=='failure' and run.get('run_attempt')==1
            and all((run.get(k) or {}).get('id')==REPO_ID and
                    (run.get(k) or {}).get('full_name','').lower()==REPO
                    for k in ('repository','head_repository')),'Wrong previous Intel preflight run')
    require(workflow_check(get)==INTEL_PREFLIGHT_WORKFLOW_SHA,'Previous Intel preflight workflow differs')
    jobs=_rows(get(root+'/attempts/1/jobs?per_page=100'),'jobs')
    require(len(jobs)==2 and {j.get('name') for j in jobs}=={'plan',JOB},'Unexpected Intel preflight jobs')
    p=next(j for j in jobs if j['name']=='plan');j=next(j for j in jobs if j['name']==JOB)
    require(p.get('id')==INTEL_PREFLIGHT_PLAN and p.get('head_sha')==INTEL_PREFLIGHT_REV
            and p.get('conclusion')=='success' and p.get('status')=='completed' and p.get('labels')==['ubuntu-latest']
            and p.get('started_at')==expected['planStartedAt'] and p.get('completed_at')==expected['planCompletedAt'],
            'Wrong Intel preflight plan job')
    for step in (RELEASE_STEP,old.CHECK_STEP,CHECK_STEP):_step(p,step,'success')
    require(j.get('id')==INTEL_PREFLIGHT_JOB and j.get('head_sha')==INTEL_PREFLIGHT_REV
            and j.get('conclusion')=='failure' and j.get('status')=='completed' and j.get('labels')==[INTEL_RUNNER]
            and j.get('runner_id')==expected['runnerId'] and j.get('runner_name')==expected['runnerName']
            and j.get('started_at')==expected['jobStartedAt'] and j.get('completed_at')==expected['jobCompletedAt'],
            'Wrong assigned Intel preflight job')
    for step in ('Set up job','Подтвердить точный источник и отдельный ключ шардов',
                 'Установить фиксированные зависимости проверки PNG',
                 'Подготовить только тестовую нативную сборку исходника релиза'):_step(j,step,'success')
    cap=_step(j,old.CAPTURE_STEP,'failure');_step(j,old.UPLOAD_STEP,'skipped')
    require(cap.get('started_at')==expected['captureStartedAt'] and cap.get('completed_at')==expected['captureCompletedAt'],
            'Wrong previous Intel preflight-only interval')
    require(not _rows(get(root+'/artifacts?per_page=100'),'artifacts'),'Previous Intel preflight contained evidence')
    return expected


def source_receipt(get,workflow_check=old.verified_workflow,intel_check=intel_workflow_digest,
                   arm_check=arm_workflow_digest,last_arm_check=arm_last_workflow_digest,
                   preflight_check=intel_preflight_workflow):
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
    intel_receipt(get,intel_check)
    arm_cancellation_receipt(get,arm_check)
    arm_cancellation_receipt(get,last_arm_check,last=True)
    intel_preflight_receipt(get,preflight_check)
    return run,jobs,found,source_binding()


def owner_dispatch(run):
    return all((run.get(key) or {}).get('id')==OWNER_ID
               and (run.get(key) or {}).get('login','').lower()=='eugggeneee'
               for key in ('actor','triggering_actor'))


def reject_duplicate_dispatch(get,run_id):
    require(type(run_id) is int and run_id>0,'Missing alternate workflow run ID')
    listed=_rows(get('actions/workflows/'+Path(WORKFLOW).name+'/runs?event=workflow_dispatch&per_page=100'),
                 'workflow_runs')
    current=[r for r in listed if r.get('id')==run_id]
    require(len(current)==1 and owner_dispatch(current[0]),'Current owner alternate dispatch was not located')
    prior={INTEL_RUN:INTEL_REV,ARM_CANCEL_RUN:ARM_CANCEL_REV,ARM_LAST_RUN:ARM_LAST_REV,INTEL_PREFLIGHT_RUN:INTEL_PREFLIGHT_REV}
    require(run_id not in prior and {r.get('id') for r in listed}=={*prior,run_id}
            and len(listed)==5 and all(r.get('status')=='completed' and r.get('conclusion')=='failure'
                and r.get('head_sha')==prior[r['id']] and r.get('run_attempt')==1
                for r in listed if r.get('id')!=run_id),
            'Unexpected extra or already succeeded alternate dispatch; final serial dispatch is bounded')



def exact_serial_run(run,rid,revision,*,terminal):
    require(run.get('id')==rid and run.get('head_sha')==revision and run.get('path')==WORKFLOW
            and run.get('event')=='workflow_dispatch' and run.get('head_branch')=='main'
            and run.get('run_attempt')==1 and owner_dispatch(run)
            and all((run.get(k) or {}).get('id')==REPO_ID and
                    (run.get(k) or {}).get('full_name','').lower()==REPO
                    for k in ('repository','head_repository'))
            and ((run.get('status')=='completed' and run.get('conclusion') in ('success','failure')) if terminal
                 else (run.get('status')=='in_progress' and run.get('conclusion') is None)),
            'Wrong exact non-cancelled serial recovery run')
    return run


def _serial_job(jobs,name,revision,runner,conclusion):
    rows=[j for j in jobs if j.get('name')==name]
    require(len(rows)==1,'Incomplete serial job: '+name)
    j=rows[0]
    # GitHub can leave a skipped, never-assigned job's labels empty. The
    # immutable workflow supplies the expected label regardless; no such
    # omission is accepted for an assigned or cancelled-primary job.
    labels=j.get('labels')
    require(type(j.get('id')) is int and j['id']>0 and j.get('head_sha')==revision
            and (labels==[runner] or (conclusion=='skipped' and labels==[]))
            and j.get('status')=='completed' and j.get('conclusion')==conclusion,
            'Wrong serial job identity or outcome: '+name)
    return j


def _unassigned(j):
    require(j.get('runner_id')==0 and j.get('runner_name')==''
            and j.get('runner_group_id')==0 and j.get('runner_group_name')==''
            and j.get('steps')==[],'ARM job had runner or steps; no fallback')
    require(stamp(j['started_at'])<=stamp(j['completed_at']),'Wrong ARM cancellation interval')
    return j


def _skipped(j):
    require(j.get('runner_id') in (None,0) and not j.get('runner_name') and j.get('steps')==[],
            'Skipped serial job actually executed')


def _assigned(j):
    require(type(j.get('runner_id')) is int and j['runner_id']>0 and isinstance(j.get('runner_name'),str)
            and bool(j['runner_name']),'Successful job has no actual runner')
    return j


def verify_unassigned_primary(get,rid,revision):
    """Live fallback gate: no native setup, device, screenshots or upload can exist."""
    exact_serial_run(get(f'actions/runs/{rid}'),rid,revision,terminal=False)
    rows=_rows(get(f'actions/runs/{rid}/attempts/1/jobs?per_page=100'),'jobs')
    require(len({j.get('name') for j in rows})==len(rows) and set(j.get('name') for j in rows)
            <= {'plan',JOB,FALLBACK_GATE,FALLBACK_JOB},'Unexpected live serial job inventory')
    _assigned(_serial_job(rows,'plan',revision,'ubuntu-latest','success'))
    primary=_unassigned(_serial_job(rows,JOB,revision,RUNNER,'cancelled'))
    fallback=[j for j in rows if j.get('name')==FALLBACK_JOB]
    require(not fallback or (fallback[0].get('runner_id') in (None,0) and not fallback[0].get('runner_name')
            and not fallback[0].get('steps') and fallback[0].get('conclusion') in (None,'skipped')),
            'Intel fallback already started')
    require(not _rows(get(f'actions/runs/{rid}/artifacts?per_page=100'),'artifacts'),
            'Native artifact already exists; no fallback')
    return primary['id']


def terminal_serial_receipt(run,jobs,revision):
    """Exactly one successful native job; a failed run is accepted only for the proven fallback topology."""
    exact_serial_run(run,run['id'],revision,terminal=True)
    require(len(jobs)==4 and {j.get('name') for j in jobs}=={'plan',JOB,FALLBACK_GATE,FALLBACK_JOB},
            'Unexpected serial recovery topology')
    plan=_assigned(_serial_job(jobs,'plan',revision,'ubuntu-latest','success'))
    for step in (RELEASE_STEP,old.CHECK_STEP,CHECK_STEP):_step(plan,step,'success')
    primary=next(j for j in jobs if j['name']==JOB)
    if primary.get('conclusion')=='success':
        actual=_assigned(_serial_job(jobs,JOB,revision,RUNNER,'success'))
        gate=_serial_job(jobs,FALLBACK_GATE,revision,'ubuntu-latest','skipped');_skipped(gate)
        other=_serial_job(jobs,FALLBACK_JOB,revision,FALLBACK_RUNNER,'skipped');_skipped(other)
        require(run['conclusion']=='success','Successful ARM topology must be a successful run')
        fallback=False
    else:
        _unassigned(_serial_job(jobs,JOB,revision,RUNNER,'cancelled'))
        gate=_assigned(_serial_job(jobs,FALLBACK_GATE,revision,'ubuntu-latest','success'));_step(gate,FALLBACK_STEP,'success')
        actual=_assigned(_serial_job(jobs,FALLBACK_JOB,revision,FALLBACK_RUNNER,'success'))
        other=actual;fallback=True
        require(stamp(primary['completed_at'])<=stamp(gate['started_at'])<=stamp(gate['completed_at'])
                <=stamp(actual['started_at']),'Fallback did not follow terminal unassigned primary and gate')
    for step in old.RECOVERED_STEPS:_step(actual,step,'success')
    return dict(primaryJobId=primary['id'],gateJobId=gate['id'],fallbackJobId=other['id'],
                selectedJobId=actual['id'],selectedJobName=actual['name'],runner=actual['labels'][0],
                fallback=fallback,runConclusion=run['conclusion'])


def render_workflow(original):
    """Derive from the original immutable workflow via the reviewed three-phase generator."""
    raw=old.render_workflow(original).decode()
    raw=old.replace_once(raw,'# Only the three real fixed-date phases replace the one racy native test.',
        '# Final serial macos-15 primary with exact zero-runner Intel fallback; retain historical receipts.')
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
    raw=old.replace_once(raw,'    timeout-minutes: 160','    timeout-minutes: 190')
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
          assert os.environ['GITHUB_RUN_ATTEMPT']=='1'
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
          print('Retained exact shards 2/4; verified historical cancellations and preflight; final serial dispatch only:',receipt)
          PY_PRIOR
  app_ios:''')
    raw=old.replace_once(raw,'python3 repair/scripts/screenshots/app_ios_phase_recovery.py capture',
                         'python3 repair/scripts/screenshots/app_ios_crosspool.py capture')
    # No matrix: a skipped fallback must have one deterministic job identity.
    raw=old.replace_once(raw,'    name: iOS app motifs shard ${{ matrix.shard }}','    name: '+JOB)
    raw=old.replace_once(raw,'''    strategy:
      fail-fast: false
      max-parallel: 1
      matrix:
        shard: [3]
''','')
    raw=old.replace_once(raw,'      JOURNAL_APP_SUPPLEMENT_SHARD: ${{ matrix.shard }}',
                         "      JOURNAL_APP_SUPPLEMENT_SHARD: '3'\n      JOURNAL_SHARD3_RUNNER: "+RUNNER)
    raw=old.replace_once(raw,'app-motif-supplement-ios-shard-${{ matrix.shard }}-','app-motif-supplement-ios-shard-3-')
    prefix,body=raw.split('  app_ios:\n',1)
    primary='  app_ios:\n'+body
    fallback=old.replace_once(body,'    name: '+JOB,'    name: '+FALLBACK_JOB)
    fallback=old.replace_once(fallback,'    needs: plan',
        "    needs: fallback_gate\n    if: ${{ !cancelled() && needs.fallback_gate.result == 'success' && needs.fallback_gate.outputs.allowed == 'true' }}")
    fallback=old.replace_once(fallback,'    runs-on: '+RUNNER,'    runs-on: '+FALLBACK_RUNNER)
    fallback=old.replace_once(fallback,'      JOURNAL_SHARD3_RUNNER: '+RUNNER,
                              '      JOURNAL_SHARD3_RUNNER: '+FALLBACK_RUNNER)
    gate='''
  fallback_gate:
    name: '''+FALLBACK_GATE+'''
    needs: [plan, app_ios]
    if: ${{ always() && !cancelled() && needs.plan.result == 'success' && needs.app_ios.result == 'cancelled' }}
    runs-on: ubuntu-latest
    timeout-minutes: 5
    outputs:
      allowed: ${{ steps.unassigned.outputs.allowed }}
    steps:
      - uses: actions/checkout@fbc6f3992d24b796d5a048ff273f7fcc4a7b6c09
        with:
          ref: ${{ github.sha }}
          persist-credentials: false
          sparse-checkout: scripts
          path: repair
      - name: '''+FALLBACK_STEP+'''
        id: unassigned
        env:
          GH_TOKEN: ${{ github.token }}
        run: |
          set -euo pipefail
          [[ "$(git -C repair rev-parse HEAD)" == "$GITHUB_SHA" && "$GITHUB_WORKFLOW_SHA" == "$GITHUB_SHA" ]]
          python3 - <<'PY_UNASSIGNED'
          import os,sys
          sys.path[:0]=['repair/scripts/screenshots','repair/scripts/project']
          from app_release import api
          from penpot_motif_ios_shard3 import verify_unassigned_primary,reject_duplicate_dispatch
          assert os.environ['GITHUB_RUN_ATTEMPT']=='1' and os.environ['GITHUB_REF']=='refs/heads/main'
          run=int(os.environ['GITHUB_RUN_ID'])
          reject_duplicate_dispatch(api,run)
          from penpot_index import latest_published
          assert latest_published('beta',api=lambda route:api(route.lstrip('/'))) == 'v1.1.1-beta.27'
          job=verify_unassigned_primary(api,run,os.environ['GITHUB_SHA'])
          print('Exact unassigned ARM job; no native execution or artifact:',job)
          with open(os.environ['GITHUB_OUTPUT'],'a') as f:f.write('allowed=true\\n')
          PY_UNASSIGNED
'''
    return (prefix+primary+gate+'  app_ios_intel:\n'+fallback).encode()


def verified_workflow(revision):
    require(re.fullmatch(r'[0-9a-f]{40}',revision) is not None,'Invalid alternate workflow revision')
    original=old.git_file(old.ORIGINAL_RECIPE,old.CAPTURE_WORKFLOW)
    observed=old.git_file(revision,WORKFLOW)
    require(observed==render_workflow(original),'Unexpected alternate workflow changes')
    old.verified_workflow(revision)  # all existing three-phase/SwiftPM helpers remain byte-bound
    reviewed=Path(__file__).resolve().parents[2]/MODULE
    require(old.git_file(revision,MODULE)==reviewed.read_bytes(),'Unreviewed alternate gate implementation')
    retry=reviewed.parents[1]/'screenshots'/'app_ios_vm_retry.py'
    require(old.git_file(revision,VM_RETRY)==retry.read_bytes(),'Unreviewed VM launch recovery implementation')
    direct=reviewed.parents[1]/'screenshots'/'app_ios_intel_direct.py'
    require(old.git_file(revision,INTEL_DIRECT)==direct.read_bytes(),'Unreviewed direct Intel VM transport')
    crosspool=reviewed.parents[1]/'screenshots'/'app_ios_crosspool.py'
    require(old.git_file(revision,CROSSPOOL)==crosspool.read_bytes(),'Unreviewed native readiness wrapper')


    return hashlib.sha256(observed).hexdigest()


def validate_plan_binding(recovery,artifacts):
    alt=recovery.get('alternateShard3') or {}
    require(recovery.get('id')==SOURCE_RUN and recovery.get('attempt')==1
            and recovery.get('workflowRevision')==SOURCE_REV and recovery.get('workflowSha256')==SOURCE_WORKFLOW_SHA
            and recovery.get('sourceReceipt')==source_binding()
            and set(recovery.get('originalFailedJobs',{}))=={'2','3','4'}
            and type(alt.get('id')) is int and alt['id']>0 and alt['id'] not in (SOURCE_RUN,INTEL_RUN,ARM_CANCEL_RUN,ARM_LAST_RUN,INTEL_PREFLIGHT_RUN)
            and type(alt.get('attempt')) is int and alt['attempt']==1 and alt.get('runner') in (RUNNER,FALLBACK_RUNNER)
            and re.fullmatch(r'[0-9a-f]{40}',alt.get('workflowRevision',''))
            and re.fullmatch(r'[0-9a-f]{64}',alt.get('workflowSha256','')),
            'Invalid exact alternate shard3 binding')
    topology=alt.get('serialTopology') or {}
    ids=[topology.get(k) for k in ('primaryJobId','gateJobId','fallbackJobId')]
    require(set(topology)=={'primaryJobId','gateJobId','fallbackJobId','selectedJobId','selectedJobName','runner','fallback','runConclusion'}
            and all(type(i) is int and i>0 for i in ids) and len(set(ids))==3
            and type(topology['fallback']) is bool and topology['runner']==alt['runner']
            and ((topology['fallback'] and topology['runner']==FALLBACK_RUNNER
                  and topology['selectedJobName']==FALLBACK_JOB and topology['selectedJobId']==ids[2]
                  and topology['runConclusion'] in ('success','failure'))
                 or (not topology['fallback'] and topology['runner']==RUNNER
                  and topology['selectedJobName']==JOB and topology['selectedJobId']==ids[0]
                  and topology['runConclusion']=='success')),'Invalid serial shard3 topology binding')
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
            and asset.get('jobId')==topology['selectedJobId'],'Missing independently captured alternate shard3')
    return alt
