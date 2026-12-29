"""Local owner-only handoff for a previously verified beta.27 Penpot export."""
from __future__ import annotations

import argparse
from contextlib import contextmanager
import json
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

import penpot_beta27 as atlas
from owner_artifact import (check_owner_commit, extract, owner_account, require, run_receipt, sha256, SHA)

WORKFLOW = '.github/workflows/penpot-beta27.yml'
ATLAS = 'Journal-beta27-Penpot-verified'
HANDOFF = 'Journal-beta27-Penpot-owner-handoff'
NAMES = (atlas.NEW + '.penpot', atlas.NEW + '-captures.json', atlas.NEW + '-release.json')
DIR = Path('design/penpot')


def git(*args, cwd=None):
    return subprocess.check_output(['git', *args], cwd=cwd).decode().strip()


def pointer(data):
    return f'version https://git-lfs.github.com/spec/v1\noid sha256:{data["sha256"]}\nsize {data["size"]}\n'


def file_records(folder):
    require(folder.is_dir() and not folder.is_symlink() and set(p.name for p in folder.iterdir()) == set(NAMES),
            'Unexpected files in verified Penpot artifact')
    out = {}
    for name in NAMES:
        f = folder / name
        require(f.is_file() and not f.is_symlink() and f.stat().st_size > 0, 'Missing verified Penpot file')
        out[name] = dict(size=f.stat().st_size, sha256=sha256(f))
    return out


def seal(plan, folder, out):
    data = atlas.load_live(plan)
    base, run = os.environ['GITHUB_SHA'], int(os.environ['GITHUB_RUN_ID'])
    require(SHA.fullmatch(base) and git('rev-parse','HEAD') == base and run > 0,
            'Wrong Penpot handoff source revision')
    require(not out.exists() and not out.is_symlink(), 'Penpot handoff directory must be new')
    records = file_records(folder)
    out.mkdir()
    shutil.copyfile(plan, out / 'plan.json')
    (out / 'receipt.json').write_text(json.dumps(dict(schema='journal-penpot-owner-handoff-v1',
        run=run, base=base, files=records, planSHA256=sha256(out/'plan.json'),
        source=data['publication']['sourceRevision']), sort_keys=True, indent=2)+'\n')
    (out / 'atlas.pointer').write_text(pointer(records[NAMES[0]]))
    print('Verified Penpot artifact and LFS receipt; no Git branch was created.')


@contextmanager
def verified(run, atlas_zip, handoff_zip):
    repository = os.environ['GITHUB_REPOSITORY']
    require(repository == atlas.REPO, 'Wrong Penpot repository')
    event, artifact = run_receipt(atlas.api, repository, run, WORKFLOW, ATLAS, 'atlas', 'Сохранить полный проверенный атлас')
    event2, handoff = run_receipt(atlas.api, repository, run, WORKFLOW, HANDOFF, 'atlas', 'Сохранить доказательство для владельца')
    require(event == event2 and event.get('event') == 'workflow_dispatch' and event.get('head_branch') == 'main',
            'Wrong Penpot owner handoff workflow')
    with tempfile.TemporaryDirectory(prefix='journal-penpot-owner-') as tmp:
        out = Path(tmp)/'atlas'; proof = Path(tmp)/'proof'
        extract(atlas_zip, artifact, out, set(), set(NAMES))
        extract(handoff_zip, handoff, proof, set(), {'plan.json','receipt.json','atlas.pointer'})
        data = json.loads((proof/'receipt.json').read_bytes())
        plan = json.loads((proof/'plan.json').read_bytes())
        require(data.get('schema') == 'journal-penpot-owner-handoff-v1' and data.get('run') == run
                and data.get('base') == event['head_sha'] and data.get('source') == plan['publication']['sourceRevision']
                and data.get('planSHA256') == sha256(proof/'plan.json') and data.get('files') == file_records(out)
                and (proof/'atlas.pointer').read_text() == pointer(data['files'][NAMES[0]]),
                'Penpot owner handoff receipt mismatch')
        # Recheck the exact original native and release receipts in the owner's reviewed checkout.
        values = {'SOURCE_SHA':data['source'], 'GALLERY_SHA':plan['galleryCommit'], 'GALLERY_KEY':plan['release']['key'],
                  'RELEASE_RUN':str(plan['releaseRun']['id']), 'WIDGET_RUN':str(plan['widgetRun']['id'])}
        old = {k:os.environ.get(k) for k in values}
        try:
            os.environ.update(values)
            atlas.load_live(proof/'plan.json')
            yield data,out,proof/'plan.json'
        finally:
            for k,v in old.items():
                if v is None: os.environ.pop(k,None)
                else: os.environ[k]=v


def tracked_matches(repo, ref, records):
    for name, info in records.items():
        path = (DIR/name).as_posix()
        result = subprocess.run(['git','show',f'{ref}:{path}'],cwd=repo,capture_output=True)
        if result.returncode:
            return False
        if name == NAMES[0]:
            if result.stdout != pointer(info).encode(): return False
        elif len(result.stdout) != info['size'] or hashlib.sha256(result.stdout).hexdigest() != info['sha256']:
            return False
    return True


def stage_records(repo, data, files):
    require(not git('status','--porcelain',cwd=repo) and git('rev-parse','HEAD',cwd=repo) == data['base'],
            'Stage only in a clean checkout of the exact reviewed main revision')
    if tracked_matches(repo,'HEAD',data['files']):
        return False  # Existing immutable beta.27 atlas is never rebuilt or replaced.
    require(all(not (repo/DIR/name).exists() and not (repo/DIR/name).is_symlink() for name in NAMES),
            'Refusing to overwrite an existing Penpot export')
    for name in NAMES:
        shutil.copyfile(files/name,repo/DIR/name)
    git('lfs','install','--local',cwd=repo)
    git('lfs','track',(DIR/NAMES[0]).as_posix(),cwd=repo)
    git('add','--','.gitattributes',*((DIR/n).as_posix() for n in NAMES),cwd=repo)
    require(tracked_matches(repo,git('write-tree',cwd=repo),data['files']), 'Staged Penpot or LFS pointer mismatch')
    return True


def owner_stage(run, atlas_zip, handoff_zip, repo):
    require(os.environ.get('GITHUB_ACTIONS') != 'true', 'Penpot owner staging must be local')
    with verified(run,atlas_zip,handoff_zip) as (data,files,plan_path):
        require(Path.cwd().resolve() == repo.resolve(), 'Run from the exact reviewed repository checkout')
        changed = stage_records(repo,data,files)
        print('Ready for owner review and commit.' if changed else 'Exact immutable atlas already present; no Git changes.')


def owner_publish(run, atlas_zip, handoff_zip, repo):
    require(os.environ.get('GITHUB_ACTIONS') != 'true', 'Actions cannot publish Penpot Git commits')
    repository = os.environ['GITHUB_REPOSITORY']; emails = owner_account(repository)
    require(Path.cwd().resolve() == repo.resolve(), 'Run from the reviewed local repository checkout')
    check_owner_commit(repo,emails)
    with verified(run,atlas_zip,handoff_zip) as (data,files,plan_path):
        parent = git('rev-list','--parents','-n1','HEAD',cwd=repo).split()
        require(not git('status','--porcelain',cwd=repo) and len(parent) == 2 and parent[1] == data['base'],
                'Owner commit must have the exact reviewed parent')
        allowed={'.gitattributes',*((DIR/n).as_posix() for n in NAMES)}
        delta=set(git('diff','--name-only',data['base'],'HEAD',cwd=repo).splitlines())
        require(delta in (allowed,allowed- {'.gitattributes'}) and tracked_matches(repo,'HEAD',data['files']),
                'Owner commit must contain only the exact verified Penpot files')
        require(all(subprocess.run(['git','cat-file','-e',f'{data["base"]}:{(DIR/n).as_posix()}'],
                    cwd=repo,capture_output=True).returncode != 0 for n in NAMES), 'Cannot change a historical atlas')
        # Recreate the exact staging from the immutable artifact. This also verifies .gitattributes,
        # rather than permitting an arbitrary modification to that file in the owner commit.
        with tempfile.TemporaryDirectory(prefix='journal-penpot-stage-') as tmp:
            scratch=Path(tmp)/'stage'
            subprocess.run(['git','worktree','add','--detach',str(scratch),data['base']],cwd=repo,
                           env={**os.environ,'GIT_LFS_SKIP_SMUDGE':'1'},check=True)
            try:
                require(stage_records(scratch,data,files) and git('write-tree',cwd=scratch)==git('rev-parse','HEAD^{tree}',cwd=repo),
                        'Owner commit tree differs from independently staged artifact')
            finally:
                git('worktree','remove','--force',str(scratch),cwd=repo)
        host=f'https://github.com/{repository}.git'
        require(git('config','--get','remote.origin.url',cwd=repo)==host, 'Unexpected Penpot remote')
        branch=f'penpot/beta27-{data["source"][:12]}'; remote=f'refs/heads/{branch}'
        require(git('ls-remote','origin','refs/heads/main',cwd=repo).split()==[data['base'],'refs/heads/main']
                and not git('ls-remote','origin',remote,cwd=repo), 'Main or publication branch changed')
        git('lfs','push','origin','HEAD',cwd=repo)
        atlas.load_live(plan_path)
        require(git('ls-remote','origin','refs/heads/main',cwd=repo).split()==[data['base'],'refs/heads/main'],
                'Main changed before owner branch publication')
        git('push',f'--force-with-lease={remote}:','origin',f'HEAD:{remote}',cwd=repo)  # create-only lease
        require(git('ls-remote','origin',remote,cwd=repo).split()==[parent[0],remote], 'Penpot branch not confirmed')
        with tempfile.TemporaryDirectory(prefix='journal-penpot-readback-') as tmp:
            dest=Path(tmp)/'readback'
            git('clone','--depth=1','--filter=blob:none','--single-branch','--branch',branch,'--no-checkout',host,str(dest))
            git('lfs','install','--local',cwd=dest)
            git('sparse-checkout','init','--no-cone',cwd=dest)
            git('sparse-checkout','set','/.gitattributes',*(f'/{DIR/n}' for n in NAMES),cwd=dest)
            git('checkout',branch,cwd=dest)
            git('lfs','pull',f'--include={DIR/NAMES[0]}','--exclude=',cwd=dest)
            for name,info in data['files'].items():
                actual=dest/DIR/name
                require(actual.stat().st_size==info['size'] and sha256(actual)==info['sha256'], 'Penpot LFS readback mismatch')
        print(f'Verified owner branch {branch}; review and merge separately.')


def main():
    parser=argparse.ArgumentParser(description=__doc__); verbs=parser.add_subparsers(dest='verb',required=True)
    s=verbs.add_parser('seal')
    for key in ('plan','folder','out'):s.add_argument(key,type=Path)
    for verb in ('owner-stage','owner-publish'):
        s=verbs.add_parser(verb); s.add_argument('run',type=int)
        for key in ('atlas_zip','handoff_zip','repo'):s.add_argument(key,type=Path)
    args=parser.parse_args()
    if args.verb=='seal':seal(args.plan,args.folder,args.out)
    elif args.verb=='owner-stage':owner_stage(args.run,args.atlas_zip,args.handoff_zip,args.repo)
    else:owner_publish(args.run,args.atlas_zip,args.handoff_zip,args.repo)


if __name__=='__main__':main()
