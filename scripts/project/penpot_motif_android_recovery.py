"""One-off beta.27 Android-only capture recovery, bound to the original recipe.

The only permitted workflow difference is restoration of Flutter 3.50.3's
observed analyzer exclusion in an otherwise byte-identical release checkout.
The original fixture, probe, renderer, verifier and all data checks are reused.
"""
from __future__ import annotations

import hashlib
import re
import subprocess

ORIGINAL_RUN = 52365410311
ORIGINAL_RECIPE = '744fd5f66aa8bb8ac52fd06e3415e40f135c90ab'
CAPTURE_WORKFLOW = '.github/workflows/variations-beta27-capture.yml'
RECOVERY_WORKFLOW = '.github/workflows/variations-beta27-android-recovery.yml'
ANDROID_WIDGETS = ('pixel_6', 'pixel_tablet')
PREPARE_STEP = 'Prepare exact released production Android and unchanged native probe'
SEAL_STEP = 'Seal exact generated native Android probe and APK fixture'
VERIFY_STEP = 'Verify native appearance, meaning, host proof and every motif choice'
UPLOAD_STEP = 'Preserve verified native motif supplement'
RECOVERED_STEPS = (PREPARE_STEP, 'Build exact released production renderer for native AVD capture',
                   SEAL_STEP, 'Capture the full original and extended native matrix on the actual AVD',
                   VERIFY_STEP, UPLOAD_STEP)


def require(value, message):
    if not value:
        raise ValueError(message)


def replace_once(text, old, new):
    require(text.count(old) == 1, 'Original workflow anchor changed')
    return text.replace(old, new, 1)


# Inline, so recovery executes *no* mutable current-main recipe code. After
# normalizing this exact non-runtime analyzer migration, the existing full-tree
# diff still rejects every other tracked change. Neither lock nor source is reset.
NORMALIZE = '''          python3 - <<'PY'
          from pathlib import Path
          import subprocess
          p=Path('analysis_options.yaml')
          original=subprocess.check_output(['git','show','HEAD:analysis_options.yaml'])
          if original!=b'analyzer:\\n  exclude:\\n    - build/**\\n' or p.is_symlink() or not p.is_file():
              raise SystemExit('Unexpected released analyzer options')
          observed=p.read_bytes()
          if observed not in (original,original+b'    - android/**\\n'):
              raise SystemExit('Unexpected generated analyzer options; refusing to restore')
          if observed!=original:
              p.write_bytes(original)
              print('Restored only exact Flutter-generated Android analyzer exclusion')
          PY
'''


def render_workflow(original):
    """Mechanical allowlist from the immutable, actually executed recipe."""
    old = original.decode('utf-8')
    require(old.count('  plan:\n') == 1 and old.count('  app_ios:\n') == 1 and
            old.count('  android_motifs:\n') == 1, 'Unexpected original capture job inventory')
    plan=old[old.index('  plan:\n'):old.index('  app_ios:\n')]
    android=old[old.index('  android_motifs:\n'):]
    plan=replace_once(plan,'ref: ${{ github.sha }}','ref: ${{ env.RECIPE_SHA }}')
    plan=replace_once(plan,"          print('Exact published beta.27 and independent supplemental recipe; artifact-only')\n", '''          run=api('actions/runs/52365410311')
          assert run['id']==52365410311 and run['head_sha']==os.environ['RECIPE_SHA']
          assert run['path']=='.github/workflows/variations-beta27-capture.yml'
          assert run['event']=='workflow_dispatch' and run['head_branch']=='main'
          assert run['repository']['full_name'].lower()==run['head_repository']['full_name'].lower()=='eugggeneee/journal'
          assert run['repository']['id']==run['head_repository']['id']
          assert os.environ['GITHUB_WORKFLOW_SHA']==os.environ['GITHUB_SHA']
          print('Exact published beta.27, original recipe and run 52365410311; Android-only recovery, artifact-only')
''')
    android=replace_once(android,'RECIPE_SHA: ${{ github.sha }}','RECIPE_SHA: '+ORIGINAL_RECIPE)
    android=replace_once(android,'ref: ${{ github.sha }}','ref: ${{ env.RECIPE_SHA }}')
    for command in ('python3 scripts/acceptance/prepare.py android','flutter build apk --debug --no-pub --target-platform android-x64'):
        old_guard='          '+command+'\n          git diff --exit-code HEAD --\n'
        android=replace_once(android,old_guard,'          '+command+'\n'+NORMALIZE+'          git diff --cached --exit-code HEAD --\n          git diff --exit-code HEAD --\n')
    android=replace_once(android,"          Path(os.environ['RUNNER_TEMP'],'motif-bundle-proof.json').write_text(json.dumps(receipt),encoding='utf-8')\n", '''          assert os.environ['GITHUB_WORKFLOW_SHA']==os.environ['GITHUB_SHA'] and os.environ['GITHUB_REF']=='refs/heads/main'
          assert int(os.environ['GITHUB_RUN_ID'])!=52365410311
          receipt['recovery']=dict(originalRunId=52365410311,runId=int(os.environ['GITHUB_RUN_ID']),workflowRevision=os.environ['GITHUB_SHA'])
          Path(os.environ['RUNNER_TEMP'],'motif-bundle-proof.json').write_text(json.dumps(receipt),encoding='utf-8')
''')
    header='''# Generated exactly from the original capture's plan and Android widget job.
# See scripts/project/penpot_motif_android_recovery.py for fail-closed validation.
name: Вариативность beta.27 · восстановление только Android-виджетов
on:
  workflow_dispatch:
permissions:
  contents: read
  actions: read
concurrency:
  group: journal-beta27-variation-android-recovery
  cancel-in-progress: false
env:
  GIT_LFS_SKIP_SMUDGE: '1'
  PYTHONDONTWRITEBYTECODE: '1'
  TAG: v1.1.1-beta.27
  SOURCE_SHA: 074e57efe4dab65a1079990cedcba87e7d3ebc8b
  RECIPE_SHA: '''+ORIGINAL_RECIPE+'\njobs:\n'
    return (header+plan+android).encode('utf-8')


def git_file(revision,path):
    require(re.fullmatch(r'[0-9a-f]{40}',revision) is not None,'Invalid exact workflow revision')
    return subprocess.check_output(['git','show',revision+':'+path])


def verified_workflow(revision):
    original=git_file(ORIGINAL_RECIPE,CAPTURE_WORKFLOW)
    observed=git_file(revision,RECOVERY_WORKFLOW)
    require(observed==render_workflow(original),'Unexpected recovery workflow changes')
    return hashlib.sha256(observed).hexdigest()


def expected_native_binding(recovery):
    return dict(originalRunId=ORIGINAL_RUN,runId=recovery['id'],workflowRevision=recovery['workflowRevision'])
