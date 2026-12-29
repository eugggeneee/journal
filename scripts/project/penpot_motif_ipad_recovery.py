"""One-off iPad-only recovery of the original native supplement.

The actual original render step passed but verification failed and logs are
unavailable. Never claim a timeout or accept unverified output.
"""
from __future__ import annotations

import hashlib
from pathlib import Path
import re
import subprocess

from penpot_motif_android_recovery import ORIGINAL_RUN, ORIGINAL_RECIPE, CAPTURE_WORKFLOW, replace_once

RECOVERY_WORKFLOW = '.github/workflows/variations-beta27-ipad-recovery.yml'
MODULE = 'scripts/project/penpot_motif_ipad_recovery.py'
JOB = 'Exact released Apple motif supplement (iPad)'
ORIGINAL_JOB = 162070391808
ORIGINAL_ATTEMPT = 3
CHECK_STEP = 'Confirm exact original failed iPad verification without a complete artifact'
BIND_STEP = 'Bind exact iPad recovery run to signed native probe receipt'
FULL_STEP = 'Render full unchanged release controls and every missing motif'
RAW_STEP = 'Preserve preverification iPad evidence for diagnosis only'
VERIFY_STEP = 'Verify entire exact released matrix plus all distinct native choices'
UPLOAD_STEP = 'Preserve complete verified exact supplemental native evidence'
RECOVERED_STEPS = ('Compile exact signed release probe and seal expanded test-only JSON',BIND_STEP,
                   'Independent released reason, timeline, grammar and data oracles',
                   'Boot and install on one bounded simulator',
                   'Render and verify seven genuine medium widgets first',FULL_STEP,RAW_STEP,VERIFY_STEP,UPLOAD_STEP)


def require(ok, message):
    if not ok:
        raise ValueError(message)


def original_failure(jobs, artifacts, original_run):
    require(original_run==ORIGINAL_RUN, 'Wrong original run for iPad recovery')
    matches=[j for j in jobs if j.get('name')==JOB]
    require(len(matches)==1,'Missing or duplicate original iPad job')
    job=matches[0]
    def outcome(step):
        matches=[s.get('conclusion') for s in job.get('steps',[]) if s.get('name')==step]
        require(len(matches)==1,'Missing or duplicate original iPad step')
        return matches[0]
    require(job.get('id')==ORIGINAL_JOB and job.get('status')=='completed' and job.get('conclusion')=='cancelled'
            and outcome(FULL_STEP)=='success' and outcome(VERIFY_STEP)=='failure' and outcome(UPLOAD_STEP)=='skipped'
            and not any(a.get('name')==f'widget-motif-supplement-ios-iPad-{original_run}' for a in artifacts),
            'Original iPad exception limited to actual observed failed verification and no complete artifact')
    return dict(jobId=ORIGINAL_JOB,conclusion='cancelled',step=VERIFY_STEP,renderStep='success')


def expected_native_binding(recovery):
    return dict(originalRunId=ORIGINAL_RUN,runId=recovery['id'],workflowRevision=recovery['workflowRevision'])


def raw_name(rid):
    return f'widget-motif-supplement-ios-partial-preverify-iPad-{rid}'


def render_workflow(original):
    old=original.decode()
    require(old.count('  plan:\n')==old.count('  apple:\n')==old.count('  android_motifs:\n')==1,
            'Unexpected original capture job inventory')
    plan=old[old.index('  plan:\n'):old.index('  app_ios:\n')]
    apple=old[old.index('  apple:\n'):old.index('  android_motifs:\n')]
    plan=replace_once(plan,'ref: ${{ github.sha }}','ref: ${{ env.RECIPE_SHA }}')
    plan += '''      - uses: actions/checkout@fbc6f3992d24b796d5a048ff273f7fcc4a7b6c09
        with:
          ref: ${{ github.sha }}
          persist-credentials: false
          sparse-checkout: scripts
          path: repair
      - name: Confirm exact original failed iPad verification without a complete artifact
        env:
          GH_TOKEN: ${{ github.token }}
        run: |
          set -euo pipefail
          [[ "$(git -C repair rev-parse HEAD)" == "$GITHUB_SHA" && "$GITHUB_WORKFLOW_SHA" == "$GITHUB_SHA" ]]
          python3 - <<'PY_GATE'
          import sys
          sys.path[:0]=['scripts/screenshots','repair/scripts/project']
          from app_release import api
          from penpot_motif_ipad_recovery import original_failure,ORIGINAL_RUN,ORIGINAL_RECIPE,CAPTURE_WORKFLOW,ORIGINAL_ATTEMPT
          run=api(f'actions/runs/{ORIGINAL_RUN}')
          assert run['id']==ORIGINAL_RUN and run['head_sha']==ORIGINAL_RECIPE and run['path']==CAPTURE_WORKFLOW
          assert run['status']=='completed' and run['conclusion']=='failure' and run['event']=='workflow_dispatch' and run['head_branch']=='main' and run['run_attempt']==ORIGINAL_ATTEMPT
          assert run['repository']['id']==run['head_repository']['id']
          assert run['repository']['full_name'].lower()==run['head_repository']['full_name'].lower()=='eugggeneee/journal'
          jobs=api(f'actions/runs/{ORIGINAL_RUN}/jobs?filter=latest&per_page=100')
          found=api(f'actions/runs/{ORIGINAL_RUN}/artifacts?per_page=100')
          assert jobs['total_count']==len(jobs['jobs'])==15 and found['total_count']==len(found['artifacts'])
          print(original_failure(jobs['jobs'],found['artifacts'],ORIGINAL_RUN))
          PY_GATE
'''
    apple=replace_once(apple,'device: [iPhone, iPad]','device: [iPad]')
    apple=replace_once(apple,'timeout-minutes: 85','timeout-minutes: 120')
    apple=replace_once(apple,'RECIPE_SHA: ${{ github.sha }}','RECIPE_SHA: '+ORIGINAL_RECIPE)
    apple=replace_once(apple,'ref: ${{ github.sha }}','ref: ${{ env.RECIPE_SHA }}')
    apple=replace_once(apple,'      - name: Independent released reason, timeline, grammar and data oracles',
'''      - name: Bind exact iPad recovery run to signed native probe receipt
        run: |
          set -euo pipefail
          [[ "$DEVICE" == iPad && "$GITHUB_REF" == refs/heads/main && "$GITHUB_WORKFLOW_SHA" == "$GITHUB_SHA" ]]
          python3 - <<'PY_BIND'
          import json,os
          from pathlib import Path
          path=Path(os.environ['RUNNER_TEMP'])/'journal-apple-iPad/motif-bundle-proof.json'
          proof=json.loads(path.read_text())
          assert proof['device']=='iPad' and proof['sourceRevision']==os.environ['SOURCE_SHA'] and proof['recipeRevision']==os.environ['RECIPE_SHA']
          assert 'recovery' not in proof and int(os.environ['GITHUB_RUN_ID'])!=52365410311
          proof['recovery']=dict(originalRunId=52365410311,runId=int(os.environ['GITHUB_RUN_ID']),workflowRevision=os.environ['GITHUB_SHA'])
          path.write_text(json.dumps(proof),encoding='utf-8')
          PY_BIND
      - name: Independent released reason, timeline, grammar and data oracles''')
    apple=replace_once(apple,'      - name: Verify entire exact released matrix plus all distinct native choices\n        timeout-minutes: 12',
'''      - name: Preserve preverification iPad evidence for diagnosis only
        uses: actions/upload-artifact@330a01c490aca151604b8cf639adc76d48f6c5d4
        with:
          name: widget-motif-supplement-ios-partial-preverify-iPad-${{ github.run_id }}
          path: release-app/evidence/
          if-no-files-found: error
          compression-level: 0
          retention-days: 7
      - name: Verify entire exact released matrix plus all distinct native choices
        timeout-minutes: 30''')
    header='''# Mechanically derived from the exact original native Apple capture.
# Only iPad, bounded more generous verification, raw diagnosis-only evidence.
name: Вариативность beta.27 · восстановление iPad
on:
  workflow_dispatch:
permissions:
  contents: read
  actions: read
concurrency:
  group: journal-beta27-variation-ipad-recovery
  cancel-in-progress: false
env:
  GIT_LFS_SKIP_SMUDGE: '1'
  PYTHONDONTWRITEBYTECODE: '1'
  TAG: v1.1.1-beta.27
  SOURCE_SHA: 074e57efe4dab65a1079990cedcba87e7d3ebc8b
  RECIPE_SHA: '''+ORIGINAL_RECIPE+'\njobs:\n'
    return (header+plan+apple).encode()


def git_file(revision,path):
    require(re.fullmatch(r'[0-9a-f]{40}',revision) is not None,'Invalid exact iPad recovery workflow revision')
    return subprocess.check_output(['git','show',revision+':'+path])


def verified_workflow(revision):
    original=git_file(ORIGINAL_RECIPE,CAPTURE_WORKFLOW)
    observed=git_file(revision,RECOVERY_WORKFLOW)
    require(observed==render_workflow(original),'Unexpected iPad recovery workflow changes')
    require(git_file(revision,MODULE)==(Path(__file__).resolve().parents[2]/MODULE).read_bytes(),
            'Unreviewed iPad recovery implementation')
    return hashlib.sha256(observed).hexdigest()
