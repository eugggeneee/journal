"""Seal and validate the singular beta.27 current migration, never a generic overwrite."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

TAG='v1.1.1-beta.27'
SOURCE='074e57efe4dab65a1079990cedcba87e7d3ebc8b'
BASE='6a636f97d2305c1b9799ad89fc172f418b569481'
PRIMARY='e300e68e5ebeedf100cb07050d86fbf0c4966f42fca30128f5dc0a620ed29ae9'
CAPTURES='7c4eaa4a835ad7655d02b9921931db0ee68bd571a55289bce64867796677d037'
WORKFLOW='.github/workflows/variations-beta27-current.yml'
JOB='Единый актуальный Penpot beta.27'
STEP='Собрать один текущий атлас и независимо повторить нативную проверку'
UPLOAD='Сохранить только единый проверенный Penpot beta.27'
ARTIFACT='penpot-beta27-single-current-handoff'

def require(ok,msg):
    if not ok: raise ValueError(msg)

def digest(path):
    with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()

def validate_cap(cap,entry=None,primary_raw=None):
    base=cap['base'];plan=cap['identity'];runs=plan['captureRun'];pub=plan['publication']
    require(cap['schema']=='journal-beta27-single-current-v1' and cap['basePages']==0
            and cap['excludedHistoricalPages']==76 and cap['primaryImages']==3844
            and cap['additionalImages']==4908 and len(cap['images'])==8752
            and len(cap['baseReferences'])==674 and base['pages']==95,
            'Incomplete exact consolidation coverage')
    require(base['archiveSha256']==PRIMARY and base['capturesSha256']==CAPTURES and base['baseRevision']==BASE
            and plan['baseRevision']==BASE and plan['sourceRevision']==SOURCE
            and pub['releaseId']==500870294 and pub['sourceRevision']==SOURCE and pub['tag']==TAG,
            'Wrong original beta27 primary or published source')
    require(runs['id']==52365410311 and runs['iosRecovery']['id']==52461561697
            and runs['androidRecovery']['id']==52375360761,'Wrong exact supplement/recovery runs')
    ios=runs['iosRecovery']
    if 'alternateShard3' in ios:
        from penpot_motif_ios_shard3 import validate_plan_binding as validate_ios_binding
        alt=validate_ios_binding(ios,plan['artifacts'])
        require(alt['id'] not in {runs['id'],runs['androidRecovery']['id'],runs['ipadRecovery']['id']},
                'Alternate iOS shard3 requires a distinct native run')
    ipad=runs['ipadRecovery']
    if ipad.get('kind')=='sealed-preverify':
        from penpot_motif_ipad_seal import validate_plan_binding
        validate_plan_binding(ipad)
        asset=plan['artifacts']['iPad']
        require(asset.get('run')==ipad['id'] and asset.get('workflowRevision')==ipad['workflowRevision']
                and asset.get('name')=='widget-motif-supplement-ios-iPad-'+str(ipad['id'])
                and type(asset.get('id')) is int and asset['id']>0 and asset['id']!=ipad['sourceReceipt']['rawArtifact']['id']
                and type(asset.get('jobId')) is int and asset['jobId']>0,'Fresh sealed iPad run not bound to atlas')
    else:require(ipad['id']==52461624642,'Wrong exact iPad recovery run')
    from collections import Counter
    pages=cap['pages'];rows=cap['images'];refs=cap['baseReferences']
    page_ids={p['id'] for p in pages}
    require(len(pages)==len(page_ids) and [p['index'] for p in pages]==list(range(len(pages)))
            and sum(p['sceneCount'] for p in pages[:19])==3844
            and sum(p['sceneCount'] for p in pages[19:])==4908
            and Counter(r['pageId'] for r in rows)==Counter({p['id']:p['sceneCount'] for p in pages})
            and len(plan['artifacts'])==14,
            'Wrong current page coverage')
    if primary_raw is not None:
        require(hashlib.sha256(primary_raw).hexdigest()==CAPTURES,'Original pinned capture manifest changed')
        primary=json.loads(primary_raw)
        require(pages[:19]==primary['pages'] and len(primary['images'])==3844,'Original current pages changed')
        for original,current in zip(primary['images'],rows[:3844]):
            require({k:v for k,v in original.items() if k!='objectId'}==
                    {k:v for k,v in current.items() if k!='objectId'},'Original current native frame changed')
    byid={r['imageId']:r for r in rows}
    require(len(byid)==8752 and len({(r['profile'],r['path']) for r in rows})==8752
            and len({r['mediaId'] for r in rows})==8752
            and len({(r['group'],tuple(r['slot'])) for r in refs})==674
            and Counter(r['group'] for r in refs)=={'app':176,'widgets':498},
            'Duplicate native image or reference')
    for ref in refs:
        original=ref['original'];row=byid[original['imageId']]
        require(all(row[k]==v for k,v in original.items()) and original['pageId'] in {p['id'] for p in pages[:19]},
                'Reference does not bind retained primary')
    if entry:
        require(cap['outputSHA256']==entry['sha256'] and cap['outputBytes']==entry['bytes'],
                'Output SHA/size differs from proposed media')
    return plan

def seal(out,plan_path):
    require(os.environ.get('GITHUB_ACTIONS')=='true' and os.environ.get('GITHUB_REF')=='refs/heads/main'
            and os.environ.get('GITHUB_REPOSITORY')=='eugggeneee/journal','Trusted main workflow required')
    from penpot_current_gate import api
    from penpot_index import latest_published
    require(latest_published("beta",api=lambda route:api(route.lstrip("/")))==TAG,
            "Beta.27 is no longer the current published beta")
    cap=json.loads((out/'captures.json').read_text()); plan=validate_cap(cap)
    require(plan==json.loads(plan_path.read_text()) and digest(out/'current.penpot')==cap['outputSHA256']
            and (out/'current.penpot').stat().st_size==cap['outputBytes'],'Sealed native output differs')
    revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()
    require(revision==os.environ['GITHUB_SHA'],'Wrong workflow checkout')
    proof=dict(schema='journal-beta27-single-handoff-v1',channel='beta',tag=TAG,source=SOURCE,recipe=revision,
               run=int(os.environ['GITHUB_RUN_ID']),releaseId=500870294,atlasSHA256=cap['outputSHA256'],
               atlasBytes=cap['outputBytes'],capturesSHA256=digest(out/'captures.json'))
    (out/'proof.json').write_text(json.dumps(proof,sort_keys=True,indent=2)+'\n')

if __name__=='__main__':seal(Path(sys.argv[1]),Path(sys.argv[2]))
