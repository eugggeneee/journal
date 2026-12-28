"""Authenticate and assemble beta.27's independent, missing-only native atlas.

This never re-labels candidate/mock captures, never substitutes official release
artifacts and never mutates the immutable 95-page base Penpot archive. It uses
one separately pinned successful native supplement recipe and two readable
companion Penpot exports with explicit base references.
"""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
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
import penpot_beta25_gate as gate
import penpot_beta27 as baseline_gate
from append_beta23 import digest, git_head, safe_base
from app_release import identify, api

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


def capture_receipts(rid):
    run=api(f'actions/runs/{rid}')
    recipe=run.get('head_sha','')
    require(gate.SHA40.fullmatch(recipe) is not None, 'Invalid supplement recipe revision')
    run=baseline_gate.exact_run(rid,recipe,{CAPTURE_WORKFLOW})
    jobs=baseline_gate.latest_jobs(rid)
    gate.successful_job(jobs,'plan',('Подтвердить точный опубликованный релиз и отдельный рецепт',))
    details=[]
    for device in DEVICES:
        apple=device in ('iPhone','iPad')
        name=(f'Exact released Apple motif supplement ({device})' if apple else f'Android motifs ({device})')
        step=('Verify entire exact released matrix plus all distinct native choices','Preserve complete verified exact supplemental native evidence') if apple else ('Verify native appearance, meaning, host proof and every motif choice','Preserve verified native motif supplement')
        artifact=f'widget-motif-supplement-{"ios" if apple else "android"}-{device}-{rid}'
        details.append((device,name,step,artifact,'widget'))
    for profile in APP_PROFILES:
        ios=profile=='portrait'
        for shard in SHARDS:
            name=f'{"iOS" if ios else "Android"} app motifs shard {shard}'
            step=('Снять реальные состояния Journal на iPhone и независимо запечатать шард','Сохранить только полный верифицированный iOS шард') if ios else ('Снять реальные состояния Journal на Pixel 10','Проверить точный состав, содержание и ключ шардов','Сохранить только полный верифицированный Android шард')
            artifact=f'app-motif-supplement-{"ios" if ios else "android"}-shard-{shard}-{rid}'
            details.append((f'{profile}-{shard}',name,step,artifact,'app'))
    listed=api(f'actions/runs/{rid}/artifacts?per_page=100')
    found=listed.get('artifacts',[])
    require(listed.get('total_count')==len(found),'Incomplete supplement artifact listing')
    results={};seen=set()
    for label,job,steps,name,kind in details:
        jid=gate.successful_job(jobs,job,steps)
        candidates=[a for a in found if a.get('name')==name]
        require(candidates and all(type(a.get('id')) is int and a['id']>0 and isinstance(a.get('created_at'),str) for a in candidates),'Missing exact successful artifact: '+label)
        require(len({a['id'] for a in candidates})==len(candidates),'Duplicate artifact ID')
        item=max(candidates,key=lambda a:(a['created_at'],a['id']))
        aid=item['id'];require(aid not in seen,'Duplicate capture artifact');seen.add(aid)
        actual=api(f'actions/artifacts/{aid}'); wr=actual.get('workflow_run') or {}
        size=actual.get('size_in_bytes');sha=actual.get('digest')
        require(all(actual.get(k)==item.get(k) for k in ('id','name','digest','size_in_bytes','created_at','expired'))
            and wr.get('id')==rid and wr.get('head_sha')==recipe and wr.get('head_branch')=='main'
            and wr.get('repository_id')==run['repository']['id']==wr.get('head_repository_id')
            and actual.get('expired') is False and type(size) is int and 0<size<=zipgate.MAX_BYTES
            and isinstance(sha,str) and zipgate.SHA.fullmatch(sha),'Wrong recipe/artifact source: '+label)
        results[label]=dict(id=aid,name=name,digest=sha,size=size,run=rid,jobId=jid,kind=kind)
    require(len(results)==14,'Incomplete four native and ten app shard artifacts')
    return dict(id=rid,attempt=run['run_attempt'],recipe=recipe,url=run['html_url']),results


def plan(rid,base_revision):
    require(os.environ.get('GITHUB_REPOSITORY')==REPO and gate.SHA40.fullmatch(base_revision),'Wrong repository/base revision')
    release=normalized_release()
    run,artifacts=capture_receipts(rid)
    # The current machine workflow must descend from both the captured recipe
    # and the verified baseline atlas, not an arbitrary untrusted checkout.
    for sha in (run['recipe'],base_revision,SOURCE):
        subprocess.run(['git','merge-base','--is-ancestor',sha,'HEAD'],check=True)
    return dict(schema='journal-penpot-beta27-supplement-plan-v1',sourceRevision=SOURCE,publication=release,
                captureRun=run,artifacts=artifacts,baseRevision=base_revision)


def live_plan(path):
    saved=strict_json(path)
    current=plan(saved['captureRun']['id'],saved['baseRevision'])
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
    meta,document,prefix,pages,filemeta=safe_base(archive,receipt['archiveSha256'])
    require(len(pages)==95,'Original 95 pages must be intact')
    rows={(r['profile'],r['path']):r for r in cap['images']}
    require(len(rows)==len(cap['images'])==3844,'Original atlas image inventory duplicated/missing')
    return archive,rows,dict(archiveSha256=receipt['archiveSha256'],archiveBytes=receipt['archiveBytes'],capturesSha256=receipt['capturesSha256'],pages=95,releaseKey=cap['identity']['releaseKey'],baseRevision=data['baseRevision'],archiveName=archive.name)


def base_reference(base_rows,profile,path):
    row=base_rows.get((profile,path))
    require(row is not None and gate.SHA64.fullmatch(row['sha256']) and 'pageId' in row and 'imageId' in row,'Missing exact base reference: '+profile+'/'+path)
    return {k:row[k] for k in ('profile','path','sha256','width','height','pageId','imageId','objectId')}


def load_widgets(data,raw,app,recipe,base_rows):
    all_rows=[];refs={};receipts={}
    for device in DEVICES:
        folder=raw/'widgets'/device
        subprocess.run([sys.executable,str(recipe/'scripts/acceptance/motif_supplement.py'),'replay','--app',str(app), '--root',str(raw/'widgets'),'--device',device,'--recipe',data['captureRun']['recipe']],cwd=recipe,check=True)
        manifest=strict_json(folder/'supplement-manifest.json')
        require(manifest['sourceRevision']==SOURCE and manifest['recipeRevision']==data['captureRun']['recipe'] and manifest['newCaseCount']==MISSING[device],'Wrong missing-only widget proof')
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


def build(data,raw,app,recipe,base_root,out,*,verify_only=False):
    git_head(app,SOURCE);git_head(recipe,data['captureRun']['recipe'])
    archive,base_rows,base=checked_base(base_root,data)
    widgets,wrefs,wproof=load_widgets(data,raw,app,recipe,base_rows)
    app_rows,arefs,aproof,catalog=load_app(data,raw,app,recipe,archive,base_rows)
    from penpot_motif_companion import build_companions,verify_companions
    action=verify_companions if verify_only else build_companions
    return action(archive,base,wid_rows=widgets,wid_refs=wrefs,wid_receipts=wproof,
                            app_rows=app_rows,app_refs=arefs,app_receipts=aproof,catalog=catalog,
                            identity=data,out=out)


def main():
    p=argparse.ArgumentParser(description=__doc__);cmd=p.add_subparsers(dest='operation',required=True)
    a=cmd.add_parser('plan');a.add_argument('out',type=Path);a.add_argument('--run',type=str,required=True);a.add_argument('--base',required=True)
    for op in ('recheck','extract','build','verify'):
        a=cmd.add_parser(op);a.add_argument('plan',type=Path)
        if op=='extract':a.add_argument('out',type=Path)
        if op in ('build','verify'):
            for k in ('raw','app','recipe','base-root','out'):a.add_argument('--'+k,type=Path,required=True)
    a=p.parse_args()
    if a.operation=='plan':
        gate.dump(a.out,plan(baseline_gate.run_id(a.run),a.base));return
    data=live_plan(a.plan)
    if a.operation=='extract':extract(data,a.out)
    elif a.operation in ('build','verify'):build(data,a.raw.resolve(),a.app.resolve(),a.recipe.resolve(),a.base_root.resolve(),a.out.resolve(),verify_only=a.operation=='verify')

if __name__=='__main__':main()
