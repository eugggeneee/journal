"""Authenticate beta.27's exact native supplement and build one current document.

No old full archive is recreated, no separate companion document is written.
The original immutable 95-page primary is read solely to retain its exact
19 current pages and references. All native recovery receipts stay enforced.
"""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
from datetime import datetime
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile

from PIL import Image

import penpot_beta25_artifacts as zipgate
import penpot_current_gate as gate
import penpot_beta27 as baseline_gate
import penpot_motif_android_recovery as android_recovery
import penpot_motif_ios_recovery as ios_recovery
import penpot_motif_ios_shard3 as ios_shard3
import penpot_motif_ipad_recovery as ipad_recovery
import penpot_motif_ipad_seal as ipad_seal
from penpot_records import digest, git_head, inspect_export
from app_release import identify, api
from penpot_index import latest_published

TAG='v1.1.1-beta.27'
SOURCE='074e57efe4dab65a1079990cedcba87e7d3ebc8b'
RELEASE_ID=500870294
RELEASE_RUN=52293839786
REPO='eugggeneee/journal'
DEVICES=('iPhone','iPad','pixel_6','pixel_tablet')
APP_PROFILES=('portrait','android')
SHARDS=tuple(range(5))
BASE='Journal-1.1.1-beta.27'
MISSING=dict(zip(DEVICES,(516,656,936,936)))
MOTIFS=tuple(f'{n:02d}' for n in range(1,11))+('solid',)
CAPTURE_WORKFLOW='.github/workflows/variations-beta27-capture.yml'


def require(value,message):
    if not value:raise ValueError(message)


def strict_json(path):
    def pairs(items):
        value={}
        for k,v in items:
            require(k not in value,'Duplicate proof key: '+k);value[k]=v
        return value
    def invalid(value):raise ValueError('Non-finite proof JSON: '+value)
    return json.loads(Path(path).read_text(encoding='utf-8'),object_pairs_hook=pairs,parse_constant=invalid)


def normalized_release():
    meta=identify('beta',TAG,SOURCE)
    release=api(f'releases/tags/{TAG}')
    from app_supplement_identity import ASSETS
    require(meta['release_id']==RELEASE_ID==release['id'] and meta['assets']==ASSETS and len(release['assets'])==2 and {a['name']:a['digest'] for a in release['assets']}==ASSETS and all(a['state']=='uploaded' and type(a.get('size')) is int and a['size']>0 for a in release['assets']), 'Wrong published beta.27 binaries')
    return dict(schema='journal-published-release-v1',tag=TAG,sourceRevision=SOURCE,releaseId=RELEASE_ID,
                publishedAt=release['published_at'],releaseURL=release['html_url'],
                assets=sorted([dict(name=a['name'],digest=a['digest'],size=a['size']) for a in release['assets']],key=lambda a:a['name']))


def _exact_failed_original(run,rid,recipe):
    # This exception is deliberately limited to the actually observed run. All
    # other runs still require an unmodified successful exact_run receipt.
    repos=[run.get(k) or {} for k in ('repository','head_repository')]
    require(rid==android_recovery.ORIGINAL_RUN and recipe==android_recovery.ORIGINAL_RECIPE
            and run.get('id')==rid and run.get('head_sha')==recipe and run.get('path')==CAPTURE_WORKFLOW
            and run.get('head_branch')=='main' and run.get('event')=='workflow_dispatch'
            and run.get('status')=='completed' and run.get('conclusion')=='failure'
            and type(run.get('run_attempt')) is int and run['run_attempt']>0
            and all(r.get('full_name','').lower()==REPO for r in repos)
            and repos[0].get('id')==repos[1].get('id') and type(repos[0].get('id')) is int,
            'Not the exact completed original failed supplement run')


def _artifact_listing(rid):
    listed=api(f'actions/runs/{rid}/artifacts?per_page=100')
    found=listed.get('artifacts',[])
    require(listed.get('total_count')==len(found),'Incomplete supplement artifact listing')
    return found


def _upload_attribution(jobs,name,upload,created):
    # Link the immutable artifact to the successful *latest* upload step, not
    # simply a similarly named archive from an earlier failed/replaced attempt.
    job=next(j for j in jobs if j['name']==name)
    step=next(i for i in job['steps'] if i['name']==upload)
    def stamp(value):
        require(isinstance(value,str) and re.fullmatch(r'\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z',value),
                'Missing exact UTC artifact/job attribution')
        return datetime.fromisoformat(value.replace('Z','+00:00'))
    require(stamp(job.get('started_at'))<=stamp(step.get('started_at'))<=stamp(created)
            <=stamp(step.get('completed_at'))<=stamp(job.get('completed_at')),
            'Artifact was not created by the successful latest upload step')
    return dict(createdAt=created,uploadStartedAt=step['started_at'],uploadCompletedAt=step['completed_at'])


def capture_receipts(rid,recovery_rid=None,ios_rid=None,ipad_rid=None,ios_shard3_rid=None):
    run=api(f'actions/runs/{rid}')
    recipe=run.get('head_sha','')
    require(gate.SHA40.fullmatch(recipe) is not None, 'Invalid supplement recipe revision')
    recovery=None; ios_repair=None; pad_repair=None
    require(ios_shard3_rid is None or (type(ios_shard3_rid) is int and ios_shard3_rid>0
            and ios_rid==ios_shard3.SOURCE_RUN and ios_shard3_rid not in (rid,recovery_rid,ios_rid,ipad_rid)),
            'Alternate shard3 requires the exact distinct retained iOS recovery run')
    require(ios_rid is None or recovery_rid is not None, 'iOS recovery only applies with exact Android repair')
    require(ipad_rid is None or recovery_rid is not None and ios_rid is not None, 'iPad recovery requires the exact Android and iOS repair runs')
    if recovery_rid is None:
        run=baseline_gate.exact_run(rid,recipe,{CAPTURE_WORKFLOW})
    else:
        require(type(recovery_rid) is int and recovery_rid>0 and recovery_rid!=rid,'Invalid explicit Android recovery run ID')
        _exact_failed_original(run,rid,recipe)
        repair=api(f'actions/runs/{recovery_rid}')
        revision=repair.get('head_sha','')
        require(gate.SHA40.fullmatch(revision) is not None,'Invalid recovery workflow revision')
        repair=baseline_gate.exact_run(recovery_rid,revision,{android_recovery.RECOVERY_WORKFLOW})
        require(repair['repository']['id']==run['repository']['id'],'Different recovery repository')
        workflow_digest=android_recovery.verified_workflow(revision)
        repair_jobs=baseline_gate.latest_jobs(recovery_rid)
        require(len(repair_jobs)==3 and {j['name'] for j in repair_jobs}=={'plan',*(f'Android motifs ({d})' for d in android_recovery.ANDROID_WIDGETS)},
                'Recovery may only run its plan and two Android widget jobs')
        gate.successful_job(repair_jobs,'plan',('Подтвердить точный опубликованный релиз и отдельный рецепт',))
        recovery=dict(id=recovery_rid,attempt=repair['run_attempt'],workflowRevision=revision,
                      workflowSha256=workflow_digest,recipe=recipe,url=repair['html_url'])
    jobs=baseline_gate.latest_jobs(rid)
    gate.successful_job(jobs,'plan',('Подтвердить точный опубликованный релиз и отдельный рецепт',))
    details=[]
    for device in DEVICES:
        apple=device in ('iPhone','iPad')
        name=(f'Exact released Apple motif supplement ({device})' if apple else f'Android motifs ({device})')
        step=('Verify entire exact released matrix plus all distinct native choices','Preserve complete verified exact supplemental native evidence') if apple else ('Verify native appearance, meaning, host proof and every motif choice','Preserve verified native motif supplement')
        artifact=f'widget-motif-supplement-{"ios" if apple else "android"}-{device}'
        details.append((device,name,step,artifact,'widget'))
    for profile in APP_PROFILES:
        ios=profile=='portrait'
        for shard in SHARDS:
            name=f'{"iOS" if ios else "Android"} app motifs shard {shard}'
            step=('Снять реальные состояния Journal на iPhone и независимо запечатать шард','Сохранить только полный верифицированный iOS шард') if ios else ('Снять реальные состояния Journal на Pixel 10','Проверить точный состав, содержание и ключ шардов','Сохранить только полный верифицированный Android шард')
            artifact=f'app-motif-supplement-{"ios" if ios else "android"}-shard-{shard}'
            details.append((f'{profile}-{shard}',name,step,artifact,'app'))
    found=_artifact_listing(rid)
    if recovery:
        require(len(jobs)==15 and {j['name'] for j in jobs}=={'plan',*(d[1] for d in details)},
                'Original run must have exactly plan + 14 native capture jobs')
        failed_jobs={}
        for d in android_recovery.ANDROID_WIDGETS:
            name=f'Android motifs ({d})';job=next(j for j in jobs if j['name']==name)
            def result(name):
                matches=[s.get('conclusion') for s in job.get('steps',[]) if s['name']==name]
                require(len(matches)==1,'Missing or duplicate original failed step')
                return matches[0]
            require(job.get('status')=='completed' and job.get('conclusion')=='failure'
                    and type(job.get('id')) is int and job['id']>0
                    and result(android_recovery.PREPARE_STEP)=='failure'
                    and result(android_recovery.VERIFY_STEP)=='skipped'
                    and result(android_recovery.UPLOAD_STEP)=='skipped'
                    and not any(a.get('name')==f'widget-motif-supplement-android-{d}-{rid}' for a in found),
                    'Original exception is limited to the two observed pre-build failures')
            failed_jobs[d]=dict(jobId=job['id'],step=android_recovery.PREPARE_STEP,conclusion='failure')
        recovery['originalFailedJobs']=failed_jobs
        repair_found=_artifact_listing(recovery_rid)
        if ios_rid is not None:
            require(type(ios_rid) is int and ios_rid>0 and ios_rid not in (rid,recovery_rid),
                    'Wrong iOS recovery run identity')
            selected=ios_recovery.selected_shards(jobs,found,rid)
            if ios_shard3_rid is not None:
                require(set(selected)=={'2','3','4'},'Unexpected original failed iOS shard inventory')
                i_run,i_jobs,i_found,source_receipt=ios_shard3.source_receipt(api)
                i_revision=source_receipt['workflowRevision']
                alt_run=api(f'actions/runs/{ios_shard3_rid}')
                alt_revision=alt_run.get('head_sha','')
                require(gate.SHA40.fullmatch(alt_revision) is not None,'Invalid alternate iOS shard3 revision')
                alt_run=baseline_gate.exact_run(ios_shard3_rid,alt_revision,{ios_shard3.WORKFLOW})
                require(alt_run['repository']['id']==run['repository']['id']==i_run['repository']['id'],
                        'Different alternate iOS shard3 repository')
                alt_digest=ios_shard3.verified_workflow(alt_revision)
                alt_jobs=baseline_gate.latest_jobs(ios_shard3_rid)
                require(len(alt_jobs)==2 and {j['name'] for j in alt_jobs}=={'plan',ios_shard3.JOB},
                        'Alternate iOS recovery must run only plan and shard3')
                gate.successful_job(alt_jobs,'plan',(ios_shard3.RELEASE_STEP,ios_recovery.CHECK_STEP,ios_shard3.CHECK_STEP))
                gate.successful_job(alt_jobs,ios_shard3.JOB,ios_recovery.RECOVERED_STEPS)
                require(next(j for j in alt_jobs if j['name']==ios_shard3.JOB).get('labels')==[ios_shard3.RUNNER],
                        'Alternate iOS capture did not use the exact different runner')
                alt_found=_artifact_listing(ios_shard3_rid)
                require(len(alt_found)==1 and alt_found[0]['name']==f'app-motif-supplement-ios-shard-3-{ios_shard3_rid}',
                        'Alternate iOS recovery may upload only one verified native shard3')
                ios_repair=dict(id=ios_rid,attempt=1,workflowRevision=i_revision,
                                workflowSha256=source_receipt['workflowSha256'],recipe=recipe,url=i_run['html_url'],
                                originalFailedJobs=selected,sourceReceipt=source_receipt,
                                alternateShard3=dict(id=ios_shard3_rid,attempt=alt_run['run_attempt'],
                                    workflowRevision=alt_revision,workflowSha256=alt_digest,runner=ios_shard3.RUNNER,
                                    url=alt_run['html_url']))
            else:
                i_run=api(f'actions/runs/{ios_rid}')
                i_revision=i_run.get('head_sha','')
                require(gate.SHA40.fullmatch(i_revision) is not None,'Invalid iOS recovery revision')
                i_run=baseline_gate.exact_run(ios_rid,i_revision,{ios_recovery.RECOVERY_WORKFLOW})
                require(i_run['repository']['id']==run['repository']['id'],'Different iOS recovery repository')
                i_digest=ios_recovery.verified_workflow(i_revision)
                i_jobs=baseline_gate.latest_jobs(ios_rid)
                require(len(i_jobs)==len(selected)+1 and {j['name'] for j in i_jobs}==
                        {'plan',*(f'iOS app motifs shard {n}' for n in selected)},
                        'iOS recovery job set must match the missing original shards')
                gate.successful_job(i_jobs,'plan',('Подтвердить точный опубликованный релиз и отдельный рецепт',ios_recovery.CHECK_STEP))
                i_found=_artifact_listing(ios_rid)
                require(len(i_found)==len(selected) and {a.get('name') for a in i_found}==
                        {f'app-motif-supplement-ios-shard-{n}-{ios_rid}' for n in selected},
                        'Unexpected iOS recovery artifact set')
                ios_repair=dict(id=ios_rid,attempt=i_run['run_attempt'],workflowRevision=i_revision,
                                workflowSha256=i_digest,recipe=recipe,url=i_run['html_url'],originalFailedJobs=selected)
        if ipad_rid is not None:
            require(type(ipad_rid) is int and ipad_rid>0 and ipad_rid not in (rid,recovery_rid,ios_rid),
                    'Wrong iPad recovery run identity')
            require(run['run_attempt']==ipad_recovery.ORIGINAL_ATTEMPT,'Original iPad attempt changed')
            pad_failed=ipad_recovery.original_failure(jobs,found,rid)
            p_run=api(f'actions/runs/{ipad_rid}')
            p_revision=p_run.get('head_sha','')
            require(gate.SHA40.fullmatch(p_revision) is not None,'Invalid iPad recovery revision')
            if p_run.get('path')==ipad_seal.WORKFLOW:
                p_run=baseline_gate.exact_run(ipad_rid,p_revision,{ipad_seal.WORKFLOW})
                require(p_run['repository']['id']==run['repository']['id'],'Different sealed iPad recovery repository')
                p_digest=ipad_seal.verified_seal_workflow(p_revision)
                p_jobs=baseline_gate.latest_jobs(ipad_rid)
                require(len(p_jobs)==1 and p_jobs[0]['name']==ipad_seal.JOB,
                        'Unexpected fresh iPad verification job inventory')
                gate.successful_job(p_jobs,ipad_seal.JOB,ipad_seal.STEPS)
                p_found=_artifact_listing(ipad_rid)
                require(len(p_found)==1 and p_found[0]['name']==f'widget-motif-supplement-ios-iPad-{ipad_rid}',
                        'Fresh seal must upload exactly one complete artifact')
                source_receipt=ipad_seal.source_receipt()
                diag_id=source_receipt['rawArtifact']['id']
                pad_repair=dict(id=ipad_rid,attempt=p_run['run_attempt'],workflowRevision=p_revision,
                                workflowSha256=p_digest,recipe=recipe,url=p_run['html_url'],
                                originalFailedJob=pad_failed,kind='sealed-preverify',sourceReceipt=source_receipt)
                ipad_seal.validate_plan_binding(pad_repair)
            else:
                p_run=baseline_gate.exact_run(ipad_rid,p_revision,{ipad_recovery.RECOVERY_WORKFLOW})
                require(p_run['repository']['id']==run['repository']['id'],'Different iPad recovery repository')
                p_digest=ipad_recovery.verified_workflow(p_revision)
                p_jobs=baseline_gate.latest_jobs(ipad_rid)
                require(len(p_jobs)==2 and {j['name'] for j in p_jobs}=={'plan',ipad_recovery.JOB},
                        'iPad recovery must contain only plan and native iPad')
                gate.successful_job(p_jobs,'plan',('Подтвердить точный опубликованный релиз и отдельный рецепт',ipad_recovery.CHECK_STEP))
                p_found=_artifact_listing(ipad_rid)
                require(len(p_found)==2 and {a.get('name') for a in p_found}==
                        {ipad_recovery.raw_name(ipad_rid),f'widget-motif-supplement-ios-iPad-{ipad_rid}'}
                        and len({a.get('id') for a in p_found})==2,'Unexpected iPad recovery artifact set')
                diag=next(a for a in p_found if a['name']==ipad_recovery.raw_name(ipad_rid))
                diag_id=diag.get('id')
                require(type(diag_id) is int and diag_id>0,'Invalid diagnosis-only artifact ID')
                diag_actual=api(f'actions/artifacts/{diag_id}');diag_run=diag_actual.get('workflow_run') or {}
                require(all(diag_actual.get(k)==diag.get(k) for k in ('id','name','digest','size_in_bytes','created_at','expired'))
                        and diag_run.get('id')==ipad_rid and diag_run.get('head_sha')==p_revision
                        and diag_run.get('head_branch')=='main'
                        and diag_run.get('repository_id')==p_run['repository']['id']==diag_run.get('head_repository_id')
                        and type(diag_actual.get('size_in_bytes')) is int and diag_actual['size_in_bytes']>0
                        and isinstance(diag_actual.get('digest'),str) and zipgate.SHA.fullmatch(diag_actual['digest']),
                        'Wrong diagnosis-only iPad artifact provenance')
                diag_stamp=_upload_attribution(p_jobs,ipad_recovery.JOB,ipad_recovery.RAW_STEP,diag_actual['created_at'])
                pad_repair=dict(id=ipad_rid,attempt=p_run['run_attempt'],workflowRevision=p_revision,
                                workflowSha256=p_digest,recipe=recipe,url=p_run['html_url'],originalFailedJob=pad_failed,
                                diagnosisOnly=dict(id=diag_id,name=diag['name'],digest=diag['digest'],**diag_stamp))
    results={};seen=set()
    for label,job,steps,prefix,kind in details:
        recovered=recovery is not None and label in android_recovery.ANDROID_WIDGETS
        actual_run=repair if recovered else run
        actual_rid=recovery_rid if recovered else rid
        actual_recipe=revision if recovered else recipe
        actual_jobs=repair_jobs if recovered else jobs
        actual_found=repair_found if recovered else found
        if recovered:steps=android_recovery.RECOVERED_STEPS
        if ios_repair and label.startswith('portrait-') and label.split('-',1)[1] in selected:
            if ios_shard3_rid is not None and label=='portrait-3':
                actual_run,actual_rid,actual_recipe,actual_jobs,actual_found=alt_run,ios_shard3_rid,alt_revision,alt_jobs,alt_found
            else:
                actual_run,actual_rid,actual_recipe,actual_jobs,actual_found=i_run,ios_rid,i_revision,i_jobs,i_found
            steps=ios_recovery.RECOVERED_STEPS
        if pad_repair and label=='iPad':
            actual_run,actual_rid,actual_recipe,actual_jobs,actual_found=p_run,ipad_rid,p_revision,p_jobs,p_found
            if pad_repair.get("kind")=="sealed-preverify":job,steps=ipad_seal.JOB,ipad_seal.STEPS
            else:steps=ipad_recovery.RECOVERED_STEPS
        name=f'{prefix}-{actual_rid}'
        jid=gate.successful_job(actual_jobs,job,steps)
        candidates=[a for a in actual_found if a.get('name')==name]
        require(candidates and all(type(a.get('id')) is int and a['id']>0 and isinstance(a.get('created_at'),str) for a in candidates),'Missing exact successful artifact: '+label)
        require(len({a['id'] for a in candidates})==len(candidates),'Duplicate artifact ID')
        if recovery:require(len(candidates)==1,'Ambiguous same-name capture artifact: '+label)
        item=max(candidates,key=lambda a:(a['created_at'],a['id']))
        aid=item['id'];require(aid not in seen,'Duplicate capture artifact');seen.add(aid)
        actual=api(f'actions/artifacts/{aid}'); wr=actual.get('workflow_run') or {}
        size=actual.get('size_in_bytes');sha=actual.get('digest')
        require(all(actual.get(k)==item.get(k) for k in ('id','name','digest','size_in_bytes','created_at','expired'))
            and wr.get('id')==actual_rid and wr.get('head_sha')==actual_recipe and wr.get('head_branch')=='main'
            and wr.get('repository_id')==actual_run['repository']['id']==wr.get('head_repository_id')
            and actual.get('expired') is False and type(size) is int and 0<size<=zipgate.MAX_BYTES
            and isinstance(sha,str) and zipgate.SHA.fullmatch(sha),'Wrong recipe/artifact source: '+label)
        results[label]=dict(id=aid,name=name,digest=sha,size=size,run=actual_rid,jobId=jid,kind=kind)
        if recovery:
            results[label].update(_upload_attribution(actual_jobs,job,steps[-1],actual['created_at']))
            results[label]['workflowRevision']=actual_recipe
    require(not pad_repair or diag_id not in seen,'Diagnosis-only iPad artifact cannot be selected as a native original')
    require(len(results)==14,'Incomplete four native and ten app shard artifacts')
    if ios_shard3_rid is not None:ios_shard3.validate_plan_binding(ios_repair,results)
    origin=dict(id=rid,attempt=run['run_attempt'],recipe=recipe,url=run['html_url'])
    if recovery:origin.update(conclusion='failure',androidRecovery=recovery)
    if ios_repair:origin['iosRecovery']=ios_repair
    if pad_repair:origin['ipadRecovery']=pad_repair
    return origin,results


def plan(rid,base_revision,recovery_rid=None,ios_rid=None,ipad_rid=None,ios_shard3_rid=None):
    require(os.environ.get('GITHUB_REPOSITORY')==REPO and gate.SHA40.fullmatch(base_revision),'Wrong repository/base revision')
    release=normalized_release()
    run,artifacts=capture_receipts(rid,recovery_rid,ios_rid,ipad_rid,ios_shard3_rid)
    # The current machine workflow must descend from the captured recipe,
    # allowlisted recovery workflow (if used), and the verified baseline atlas.
    revisions=[run['recipe'],base_revision,SOURCE]
    for key in ('androidRecovery','iosRecovery','ipadRecovery'):
        if key in run:revisions.append(run[key]['workflowRevision'])
    if ios_shard3_rid is not None:revisions.append(run['iosRecovery']['alternateShard3']['workflowRevision'])
    for sha in revisions:
        subprocess.run(['git','merge-base','--is-ancestor',sha,'HEAD'],check=True)
    return dict(schema='journal-penpot-beta27-supplement-plan-v1',sourceRevision=SOURCE,publication=release,
                captureRun=run,artifacts=artifacts,baseRevision=base_revision)


def live_plan(path):
    saved=strict_json(path)
    args=[saved['captureRun']['id'],saved['baseRevision'],saved['captureRun'].get('androidRecovery',{}).get('id')]
    if 'iosRecovery' in saved['captureRun']:args.append(saved['captureRun']['iosRecovery']['id'])
    if 'ipadRecovery' in saved['captureRun']:args.append(saved['captureRun']['ipadRecovery']['id'])
    alt=saved['captureRun'].get('iosRecovery',{}).get('alternateShard3')
    current=plan(*args,ios_shard3_rid=alt['id']) if alt else plan(*args)
    require(saved==current,'Supplement release/artifact receipts changed')
    return current


def extract_app(path,output,profile):
    prefix=PurePosixPath('ios/portrait' if profile=='portrait' else 'android/portrait')
    require(not output.exists() and not output.is_symlink(),'New exact app artifact directory required')
    output.mkdir()
    with zipfile.ZipFile(path) as z:
        entries=z.infolist();require(0<len(entries)<=zipgate.MAX_FILES and sum(x.file_size for x in entries)<=zipgate.MAX_BYTES,'Unsafe app artifact footprint')
        seen=set()
        for i in entries:
            name=i.filename;p=PurePosixPath(name);clean=name.rstrip('/');mode=stat.S_IFMT(i.external_attr>>16)
            require(i.orig_filename==name and not p.is_absolute() and '\\' not in name and clean==p.as_posix()
                    and all(k not in ('','.','..') for k in clean.split('/')) and p not in seen
                    and mode in (0,stat.S_IFDIR if i.is_dir() else stat.S_IFREG) and not (i.flag_bits&1)
                    and (p.is_relative_to(prefix) or i.is_dir() and prefix.is_relative_to(p)),'Unsafe app capture member')
            seen.add(p)
            target=output.joinpath(*p.parts)
            if i.is_dir():target.mkdir(parents=True,exist_ok=True)
            else:
                target.parent.mkdir(parents=True,exist_ok=True)
                with z.open(i) as ins,target.open('xb') as outs:shutil.copyfileobj(ins,outs)
    require((output/prefix/'capture.json').is_file(),'Missing sealed app capture receipt')


def extract(data,out):
    require(not out.exists() and out.parent.is_dir(),'Native output must be a new directory')
    with tempfile.TemporaryDirectory(prefix='supplement-artifacts-',dir=out.parent) as tmp:
        tmp=Path(tmp);stage=tmp/'stage';stage.mkdir();widgets=stage/'widgets';widgets.mkdir();apps=stage/'apps';apps.mkdir()
        for label,receipt in data['artifacts'].items():
            path=tmp/(label+'.zip')
            with path.open('xb') as stream:
                subprocess.run(['gh','api','--method','GET',f"repos/{REPO}/actions/artifacts/{receipt['id']}/zip"],stdout=stream,check=True)
            zipgate.check_zip(path,receipt)
            if receipt['kind']=='widget':zipgate.extract_device(path,widgets,label)
            else:extract_app(path,apps/label,label.rsplit('-',1)[0])
            path.unlink()
        require(set(p.name for p in widgets.iterdir())==set(DEVICES) and set(p.name for p in apps.iterdir())=={f'{p}-{n}' for p in APP_PROFILES for n in SHARDS},'Incomplete supplement extraction')
        stage.rename(out)


def checked_base(root,data):
    git_head(root,data['baseRevision'])
    directory=root/'design/penpot'
    archive=directory/(BASE+'.penpot');captures=directory/(BASE+'-captures.json');summary=directory/(BASE+'-release.json')
    cap=strict_json(captures);receipt=strict_json(summary)
    require(receipt['release']==data['publication'] and receipt['pages']==95 and receipt['originalFrames']==1196 and receipt['widgetFrames']==2648,
            'Wrong verified original beta.27 atlas')
    require(receipt['gallery']['publication']==data['publication'] and receipt['gallery']['widgetRun']['id']==RELEASE_RUN,
            'Wrong original gallery/native run provenance')
    require(receipt['archiveSha256']==digest(archive) and receipt['archiveBytes']==archive.stat().st_size
            and receipt['capturesSha256']==digest(captures) and cap['outputSHA256']==receipt['archiveSha256'] and cap['outputBytes']==receipt['archiveBytes'], 'Original atlas bytes or capture receipt changed')
    require(cap['identity']['source']==SOURCE and cap['identity']['tag']==TAG and cap['nativeImageCount']==1196 and cap['widgetImageCount']==2648 and cap['basePages']==76 and cap['newPages']==19,'Wrong baseline capture identity')
    require(cap['identity']['recipe']==receipt['gallery']['release']['recipe'] and cap['identity']['releaseKey']==receipt['gallery']['release']['key'], 'Original gallery recipe/key changed')
    meta,document,prefix,pages,filemeta=inspect_export(archive,receipt['archiveSha256'])
    require(len(pages)==95,'Original 95 pages must be intact')
    rows={(r['profile'],r['path']):r for r in cap['images']}
    require(len(rows)==len(cap['images'])==3844,'Original atlas image inventory duplicated/missing')
    return archive,rows,dict(archiveSha256=receipt['archiveSha256'],archiveBytes=receipt['archiveBytes'],capturesSha256=receipt['capturesSha256'],pages=95,releaseKey=cap['identity']['releaseKey'],baseRevision=data['baseRevision'],archiveName=archive.name)


def base_reference(base_rows,profile,path):
    row=base_rows.get((profile,path))
    require(row is not None and gate.SHA64.fullmatch(row['sha256']) and 'pageId' in row and 'imageId' in row,'Missing exact base reference: '+profile+'/'+path)
    return {k:row[k] for k in ('profile','path','sha256','width','height','pageId','imageId','objectId')}


def _check_native_binding(data,device,receipt):
    recovery=data['captureRun'].get('androidRecovery')
    if recovery and device in android_recovery.ANDROID_WIDGETS:
        require(receipt.get('recovery')==android_recovery.expected_native_binding(recovery),
                'Native APK receipt does not bind the exact recovery run/workflow')
    elif data['captureRun'].get('ipadRecovery') and device=='iPad':
        recovery=data['captureRun']['ipadRecovery']
        if recovery.get('kind')=='sealed-preverify':
            source=ipad_seal.validate_plan_binding(recovery)
            expected=dict(originalRunId=ipad_recovery.ORIGINAL_RUN,runId=source['runId'],
                          workflowRevision=source['workflowRevision'])
        else:
            expected=ipad_recovery.expected_native_binding(recovery)
        require(receipt.get('recovery')==expected,'Signed native iPad receipt does not bind exact source recovery run/workflow')
    else:require('recovery' not in receipt,'Unexpected recovery binding in original native receipt')


def load_widgets(data,raw,app,recipe,base_rows):
    all_rows=[];refs={};receipts={}
    for device in DEVICES:
        folder=raw/'widgets'/device
        subprocess.run([sys.executable,str(recipe/'scripts/acceptance/motif_supplement.py'),'replay','--app',str(app), '--root',str(raw/'widgets'),'--device',device,'--recipe',data['captureRun']['recipe']],cwd=recipe,check=True)
        manifest=strict_json(folder/'supplement-manifest.json')
        require(manifest['sourceRevision']==SOURCE and manifest['recipeRevision']==data['captureRun']['recipe'] and manifest['newCaseCount']==MISSING[device],'Wrong missing-only widget proof')
        _check_native_binding(data,device,manifest['buildProof'])
        recovery=data['captureRun'].get('ipadRecovery',{})
        if device=='iPad' and recovery.get('kind')=='sealed-preverify':
            ipad_seal.verify_sealed_folder(folder,recovery)
        missing={r['id']:r for r in manifest['newCaptures']}
        require(len(missing)==len(manifest['newCaptures'])==MISSING[device],'Incomplete supplementary widget inventory')
        for group in manifest['comparisonGroups']:
            require({c['motif'] for c in group['choices']}==set(MOTIFS) and len(group['choices'])==11,'Wrong widget comparison group')
            for choice in group['choices']:
                key=(device,group['family'],group['kind'],group['theme'],choice['motif'])
                if choice['id'] in missing: continue
                path=choice['id']+'.png';ref=base_reference(base_rows,device,path)
                require(key not in refs,'Duplicate base widget reference')
                refs[key]=ref
        for row in missing.values():
            path=folder/row['path'];require(path.is_file() and not path.is_symlink() and digest(path)==row['sha256'] and (device,row['path']) not in base_rows,'Changed/duplicate native widget original')
            all_rows.append(dict(profile=device,file=path,supplemental=False,**row))
        receipts[device]=dict(manifestSha256=digest(folder/'supplement-manifest.json'),fullManifestSha256=manifest['fullManifestSha256'],nativeBuild=manifest['buildProof'],artifact=data['artifacts'][device])
    require(len(all_rows)==3044 and len(refs)==498,'Invalid complete widget motif closure')
    return all_rows,refs,receipts


def rgba_area(image):
    with Image.open(image) as im:
        im.load();w,h=im.size
        return hashlib.sha256(im.convert('RGBA').crop((0,round(h*.075),w,round(h*.88))).tobytes()).hexdigest()


def load_app(data,raw,app,recipe,base_archive,base_rows):
    reg=recipe/'scripts/screenshots/app_home_supplement.py'
    catalog=json.loads(subprocess.check_output([sys.executable,str(reg),'--catalog'],cwd=recipe))
    require(len(catalog)==510 and len({r['scene'] for r in catalog})==510 and Counter(r['origin'] for r in catalog)=={'supplement':466,'baseline':44},'Invalid supplemental app catalogue')
    by_new={r['scene']:r for r in catalog if r['origin']=='supplement'}
    rows=[];receipts={};refs={};hashes={}
    for profile in APP_PROFILES:
        for n in SHARDS:
            label=f'{profile}-{n}';folder=raw/'apps'/label/('ios/portrait' if profile=='portrait' else 'android/portrait')
            key=subprocess.check_output([sys.executable,str(recipe/'scripts/screenshots/app_supplement_identity.py'),'--recipe',data['captureRun']['recipe'],'--shard',str(n)],cwd=recipe,text=True).strip()
            env={**os.environ,'JOURNAL_APP_SUPPLEMENT_SHARD':str(n)}
            i_repair=data['captureRun'].get('iosRecovery')
            if profile=='portrait' and i_repair and str(n) in i_repair['originalFailedJobs']:
                actual=i_repair.get('alternateShard3') if n==3 else None
                selected_repair=actual or i_repair
                verifier=Path(__file__).resolve().parents[2]/ios_recovery.RECOVERY_MODULE
                subprocess.run([sys.executable,str(verifier),'verify','--app',str(app),'--recipe',str(recipe),
                    '--out',str(folder),'--shard',str(n),'--run',str(selected_repair['id']),
                    '--revision',selected_repair['workflowRevision']],cwd=recipe,env=env,check=True)
            else:
                subprocess.run([sys.executable,str(recipe/'scripts/screenshots/app_capture.py'),'verify','--profile',profile,'--app',str(app),'--root',str(folder),'--tag',TAG,'--source',SOURCE,'--recipe',data['captureRun']['recipe'],'--key',key],cwd=recipe,env=env,check=True)
            capture=strict_json(folder/'capture.json');require(capture['scope']==f'motif-supplement-{n}' and capture['source']==SOURCE and capture['releaseKey']==key,'Wrong isolated capture seal')
            expected={f'{theme}/{r["scene"]}.png' for r in by_new.values() if r['shard']==n for theme in ('light','dark')}
            require(set(k for k in capture['files'] if k.endswith('.png'))==expected,'Wrong actual app shard inventory')
            for path in sorted(expected):
                theme,filename=path.split('/');row=by_new[filename.removesuffix('.png')];png=folder/path
                require(digest(png)==capture['files'][path] and (profile,path) not in base_rows,'Changed/duplicate app PNG')
                with Image.open(png) as im:w,h=im.size
                hashes[(profile,row['scene'],theme)]=rgba_area(png)
                rows.append(dict(profile=profile,theme=theme,path=path,file=png,sha256=capture['files'][path],width=w,height=h,sourceRevision=SOURCE,**row))
            receipts[label]=dict(captureSha256=digest(folder/'capture.json'),proofSha256=digest(folder/'proof.json'),key=key,artifact=data['artifacts'][label])
    require(len(rows)==1864,'Incomplete actual app supplementary originals')
    with zipfile.ZipFile(base_archive) as z:
        for semantic in catalog:
            if semantic['origin']!='baseline':continue
            for profile in APP_PROFILES:
                for theme in ('light','dark'):
                    r=base_reference(base_rows,profile,f'{theme}/{semantic["baseScene"]}.png')
                    blob=z.read(f'objects/{r["objectId"]}.png')
                    require(hashlib.sha256(blob).hexdigest()==r['sha256'],'Original base alias PNG changed')
                    key=(profile,semantic['scene'],theme);refs[key]=r;hashes[key]=rgba_area(io.BytesIO(blob))
    require(len(refs)==176 and len(hashes)==2040,'Incomplete 510 semantic cases × theme × platform')
    for profile in APP_PROFILES:
        for theme in ('light','dark'):
            groups=defaultdict(set)
            for r in catalog:groups[(r['state'],r['fold'])].add(hashes[(profile,r['scene'],theme)])
            require(len(groups)==51 and all(len(v)==10 for v in groups.values()),'Artwork variants must be visibly distinct in all app states/folds: '+profile+'/'+theme)
    return rows,refs,receipts,catalog


def build(data,raw,app,recipe,base_root,out):
    require(latest_published("beta",api=lambda route:api(route.lstrip("/")))==TAG,
            "Refusing to rebuild a historical beta.27 after a newer beta publication")
    git_head(app,SOURCE);git_head(recipe,data['captureRun']['recipe'])
    archive,base_rows,base=checked_base(base_root,data)
    widgets,wrefs,wproof=load_widgets(data,raw,app,recipe,base_rows)
    app_rows,arefs,aproof,catalog=load_app(data,raw,app,recipe,archive,base_rows)
    from penpot_motif_consolidate import build as single_current
    return single_current(archive, base_root/'design/penpot'/(BASE+'-captures.json'),base,
                            wid_rows=widgets,wid_refs=wrefs,wid_receipts=wproof,
                            app_rows=app_rows,app_refs=arefs,app_receipts=aproof,catalog=catalog,
                            identity=data,out=out)


def main():
    p=argparse.ArgumentParser(description=__doc__);cmd=p.add_subparsers(dest='operation',required=True)
    a=cmd.add_parser('plan');a.add_argument('out',type=Path);a.add_argument('--run',type=str,required=True);a.add_argument('--base',required=True);a.add_argument('--recovery-run',type=str);a.add_argument('--ios-recovery-run',type=str);a.add_argument('--ipad-recovery-run',type=str);a.add_argument('--ios-shard3-run',type=str)
    for op in ('recheck','extract','consolidate','verify-consolidated'):
        a=cmd.add_parser(op);a.add_argument('plan',type=Path)
        if op=='extract':a.add_argument('out',type=Path)
        if op in ('consolidate','verify-consolidated'):
            for k in ('raw','app','recipe','base-root','out'):a.add_argument('--'+k,type=Path,required=True)
    a=p.parse_args()
    if a.operation=='plan':
        gate.dump(a.out,plan(baseline_gate.run_id(a.run),a.base,baseline_gate.run_id(a.recovery_run) if a.recovery_run is not None else None,baseline_gate.run_id(a.ios_recovery_run) if a.ios_recovery_run is not None else None,baseline_gate.run_id(a.ipad_recovery_run) if a.ipad_recovery_run is not None else None,baseline_gate.run_id(a.ios_shard3_run) if a.ios_shard3_run is not None else None));return
    data=live_plan(a.plan)
    if a.operation=='extract':extract(data,a.out)
    elif a.operation=='verify-consolidated':
        # Re-run the exact live plan, both native replay gates, deterministic layout,
        # and all output SHA/CRC checks before comparing the independently built file.
        require(a.out.is_dir() and not a.out.is_symlink() and
                {p.name for p in a.out.iterdir()}=={'current.penpot','captures.json'},
                'Invalid single-atlas output set')
        require(all(p.is_file() and not p.is_symlink() for p in a.out.iterdir()),'Unsafe single-atlas output')
        with tempfile.TemporaryDirectory(prefix='verify-single-current-',dir=a.out.resolve().parent) as work:
            fresh=Path(work)/'fresh'
            build(data,a.raw.resolve(),a.app.resolve(),a.recipe.resolve(),a.base_root.resolve(),fresh)
            require(digest(fresh/'current.penpot')==digest(a.out/'current.penpot') and
                    (fresh/'current.penpot').stat().st_size==(a.out/'current.penpot').stat().st_size and
                    (fresh/'captures.json').read_bytes()==(a.out/'captures.json').read_bytes(),
                    'Independent single-atlas replay differs')
    elif a.operation=='consolidate':build(data,a.raw.resolve(),a.app.resolve(),a.recipe.resolve(),a.base_root.resolve(),a.out.resolve())

if __name__=='__main__':main()
