"""One-off original iOS supplemental shard recovery with independent native phase receipts."""
from __future__ import annotations

import hashlib
from pathlib import Path
import re
import subprocess

from penpot_motif_android_recovery import ORIGINAL_RUN, ORIGINAL_RECIPE, CAPTURE_WORKFLOW, replace_once

RECOVERY_WORKFLOW = '.github/workflows/variations-beta27-ios-recovery.yml'
RECOVERY_MODULE = 'scripts/screenshots/app_ios_phase_recovery.py'
PLAN_MODULE = 'scripts/project/penpot_motif_ios_recovery.py'
SPM_MODULE = 'scripts/screenshots/app_ios_spm_guard.py'
CHECK_STEP = 'Подтвердить точные исходные неудачные iOS шарды'
CAPTURE_STEP = 'Снять и запечатать три независимые фазы реального календаря iOS'
UPLOAD_STEP = 'Сохранить только полный верифицированный iOS шард'
RECOVERED_STEPS = (CAPTURE_STEP, UPLOAD_STEP)


def require(ok, message):
    if not ok:
        raise ValueError(message)


def selected_shards(jobs, artifacts, original_run):
    """Only substitute a missing failed *app* shard; never a successful upload."""
    require(original_run == ORIGINAL_RUN, 'Wrong original run for iOS recovery')
    selected = {}
    for shard in range(5):
        name = f'iOS app motifs shard {shard}'
        matches = [j for j in jobs if j.get('name') == name]
        require(len(matches) == 1, 'Missing or duplicate original iOS shard')
        job = matches[0]
        require(job.get('status') == 'completed' and job.get('conclusion') in ('success','failure','cancelled')
                and type(job.get('id')) is int and job['id'] > 0, 'Original iOS shard is not terminal')
        found = [a for a in artifacts if a.get('name') == f'app-motif-supplement-ios-shard-{shard}-{original_run}']
        if job['conclusion'] == 'success':
            require(len(found) == 1, 'Successful iOS shard has no unambiguous original artifact')
            continue
        require(not found, 'Refusing to replace an already uploaded iOS shard')
        upload = [s.get('conclusion') for s in job.get('steps',[]) if s.get('name') == UPLOAD_STEP]
        require(upload == ['skipped'] or job['conclusion'] == 'cancelled' and not job.get('steps'),
                'Original iOS upload was not proven absent')
        selected[str(shard)] = dict(jobId=job['id'],conclusion=job['conclusion'])
    require(bool(selected), 'No failed iOS app shards need recovery')
    return selected


def render_workflow(original):
    old = original.decode()
    require(old.count('  plan:\n') == old.count('  app_ios:\n') == old.count('  app_android:\n') == 1,
            'Unexpected original capture job inventory')
    plan = old[old.index('  plan:\n'):old.index('  app_ios:\n')]
    ios = old[old.index('  app_ios:\n'):old.index('  app_android:\n')]
    plan = replace_once(plan, '    runs-on: ubuntu-latest\n', '''    runs-on: ubuntu-latest
    outputs:
      shards: ${{ steps.selection.outputs.shards }}
''')
    plan = replace_once(plan, '          ref: ${{ github.sha }}\n          persist-credentials: false\n          sparse-checkout: scripts',
                         '          ref: ${{ env.RECIPE_SHA }}\n          persist-credentials: false\n          sparse-checkout: scripts')
    plan += '''      - uses: actions/checkout@fbc6f3992d24b796d5a048ff273f7fcc4a7b6c09
        with:
          ref: ${{ github.sha }}
          persist-credentials: false
          sparse-checkout: scripts
          path: repair
      - name: Подтвердить точные исходные неудачные iOS шарды
        id: selection
        env:
          GH_TOKEN: ${{ github.token }}
        run: |
          set -euo pipefail
          [[ "$(git -C repair rev-parse HEAD)" == "$GITHUB_SHA" && "$GITHUB_WORKFLOW_SHA" == "$GITHUB_SHA" ]]
          python3 - <<'PY_GATE'
          import json,os,sys
          sys.path[:0]=['scripts/screenshots','repair/scripts/project']
          from app_release import api
          from penpot_motif_ios_recovery import selected_shards,ORIGINAL_RUN,ORIGINAL_RECIPE,CAPTURE_WORKFLOW
          run=api(f'actions/runs/{ORIGINAL_RUN}')
          assert run['id']==ORIGINAL_RUN and run['head_sha']==ORIGINAL_RECIPE and run['path']==CAPTURE_WORKFLOW
          assert run['status']=='completed' and run['conclusion']=='failure' and run['event']=='workflow_dispatch' and run['head_branch']=='main'
          assert run['repository']['id']==run['head_repository']['id']
          assert run['repository']['full_name'].lower()==run['head_repository']['full_name'].lower()=='eugggeneee/journal'
          jobs=api(f'actions/runs/{ORIGINAL_RUN}/jobs?filter=latest&per_page=100')
          found=api(f'actions/runs/{ORIGINAL_RUN}/artifacts?per_page=100')
          assert jobs['total_count']==len(jobs['jobs'])==15 and found['total_count']==len(found['artifacts'])
          shards=selected_shards(jobs['jobs'],found['artifacts'],ORIGINAL_RUN)
          with open(os.environ['GITHUB_OUTPUT'],'a') as f: f.write('shards='+json.dumps([int(s) for s in shards])+'\\n')
          print('Verified actual failed, unuploaded iOS app shards:',shards)
          PY_GATE
'''
    ios = replace_once(ios, '    timeout-minutes: 90', '    timeout-minutes: 160')
    ios = replace_once(ios, '        shard: [0, 1, 2, 3, 4]', '        shard: ${{ fromJSON(needs.plan.outputs.shards) }}')
    ios = replace_once(ios, '          ref: ${{ github.sha }}\n          persist-credentials: false\n          sparse-checkout: scripts',
                        '          ref: ${{ env.RECIPE_SHA }}\n          persist-credentials: false\n          sparse-checkout: scripts')
    ios = replace_once(ios, '      - name: Подтвердить точный источник и отдельный ключ шардов',
                       '''      - uses: actions/checkout@fbc6f3992d24b796d5a048ff273f7fcc4a7b6c09
        with:
          ref: ${{ github.sha }}
          persist-credentials: false
          sparse-checkout: scripts
          path: repair
      - name: Подтвердить точный источник и отдельный ключ шардов''')
    ios = replace_once(ios, '      - name: Снять реальные состояния Journal на iPhone и независимо запечатать шард',
                       '      - name: '+CAPTURE_STEP)
    ios = replace_once(ios, '          python3 scripts/screenshots/app_ios_run.py --app capture-app --output "$RUNNER_TEMP/sealed" --work "$RUNNER_TEMP/native" --profile portrait',
                       '''          [[ "$(git -C repair rev-parse HEAD)" == "$GITHUB_SHA" && "$GITHUB_WORKFLOW_SHA" == "$GITHUB_SHA" ]]
          python3 repair/scripts/screenshots/app_ios_phase_recovery.py capture \\
            --app capture-app --recipe "$GITHUB_WORKSPACE" --raw "$RUNNER_TEMP/native" \\
            --out "$RUNNER_TEMP/sealed/ios/portrait" --shard "$JOURNAL_APP_SUPPLEMENT_SHARD" \\
            --run "$GITHUB_RUN_ID" --revision "$GITHUB_SHA"''')
    header = '''# Mechanically derived from the exact original iOS capture workflow.
# Only the three real fixed-date phases replace the one racy native test.
name: Вариативность beta.27 · восстановление календаря iOS
on:
  workflow_dispatch:
    inputs:
      app_ios_runner:
        description: Сервер портретных нативных снимков (iOS 26.2)
        type: choice
        options: [macos-26-intel, macos-15]
        default: macos-26-intel
permissions:
  contents: read
  actions: read
concurrency:
  group: journal-beta27-variation-ios-recovery
  cancel-in-progress: false
env:
  GIT_LFS_SKIP_SMUDGE: '1'
  PYTHONDONTWRITEBYTECODE: '1'
  TAG: v1.1.1-beta.27
  SOURCE_SHA: 074e57efe4dab65a1079990cedcba87e7d3ebc8b
  RECIPE_SHA: '''+ORIGINAL_RECIPE+'\njobs:\n'
    return (header+plan+ios).encode()


def git_file(revision, path):
    require(re.fullmatch(r'[0-9a-f]{40}',revision) is not None, 'Invalid exact iOS recovery workflow revision')
    return subprocess.check_output(['git','show',revision+':'+path])


def verified_workflow(revision):
    original=git_file(ORIGINAL_RECIPE,CAPTURE_WORKFLOW)
    observed=git_file(revision,RECOVERY_WORKFLOW)
    require(observed==render_workflow(original), 'Unexpected iOS recovery workflow changes')
    # All executed recovery generators/guards must byte-match the reviewed verifier.
    # This rejects a later arbitrary workflow revision with the same YAML.
    for path in (PLAN_MODULE,RECOVERY_MODULE,SPM_MODULE):
        reviewed=Path(__file__).resolve().parents[2]/path
        require(git_file(revision,path)==reviewed.read_bytes(), 'Unreviewed iOS recovery implementation')
    return hashlib.sha256(observed).hexdigest()
