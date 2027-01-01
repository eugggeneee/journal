"""Exact beta.28 Android portrait recovery policy; no change to tagged app/fixture."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess

SOURCE = '6868ca43bcaceeb7ead88cedcacc6f906d4f836b'
TAG = 'v1.1.1-beta.28'
POLICY = 'beta28-android-portrait-native-v1'
RUNNER = 'ubuntu-24.04'  # Matches the existing strict preboot host parser.
SCENES = 289


def require(ok, message):
    if not ok:
        raise ValueError(message)


def eligible(identity):
    return (identity.get('sha') == SOURCE and identity.get('recipe') != SOURCE and
            identity.get('platform') == 'android' and identity.get('profile') == 'phone-portrait')


def hardened(identity):
    required = eligible(identity)
    require(identity.get('capturePolicy') == (POLICY if required else None), 'Wrong portrait recipe policy')
    if required:
        require(identity.get('tag') == TAG and identity.get('channel') == 'beta' and
                identity.get('runner') == RUNNER and
                re.fullmatch(r'[0-9a-f]{40}', identity.get('recipe','')), 'Invalid beta28 portrait identity')
    return required


def sha(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f,'sha256').hexdigest()


def raw_timings(path):
    """Retain original reported timestamps. Never modify/re-encode the movie."""
    result = json.loads(subprocess.check_output(['ffprobe','-v','error','-select_streams','v:0',
        '-show_frames','-show_format','-show_entries','format=duration:frame=pts_time,best_effort_timestamp_time',
        '-of','json',str(path)],text=True,timeout=180))
    duration=result.get('format',{}).get('duration')
    report={'duration':duration, 'pts':[f.get('pts_time') for f in result.get('frames',[])],
            'bestEffortPTS':[f.get('best_effort_timestamp_time') for f in result.get('frames',[])]}
    for key in ('pts','bestEffortPTS'):
        try:
            vals=[float(v) for v in report[key]]; d=float(duration)
            if len(vals)<2 or not all(math.isfinite(v) for v in [*vals,d]): raise ValueError('Insufficient actual timestamps')
            i=max(range(len(vals)-1),key=lambda j:vals[j+1]-vals[j])
            report[key+'Summary']={'frames':len(vals),'first':vals[0],'last':vals[-1],
                'firstGapSeconds':vals[0],'lastGapSeconds':d-vals[-1],
                'maxGapSeconds':vals[i+1]-vals[i],'maxGapIndex':i,'from':vals[i],'to':vals[i+1]}
        except (ValueError,TypeError) as exc:
            report[key+'Error']=str(exc)
    return report


def preserve_failure(source, target, identity):
    """Separate unverified diagnostics. No successful manifest, no reuse key."""
    require(hardened(identity),'Failure diagnostics only for this exact recipe')
    body=dict(identity);key=body.pop('key')
    require(key==hashlib.sha256(json.dumps(body,sort_keys=True).encode()).hexdigest(),'Wrong diagnostic capture key')
    require(not target.exists() and not target.is_symlink(),'Refusing to overwrite diagnostics')
    target.mkdir(parents=True)
    from android_anr import FILES
    from portrait_ready import RECEIPT, STARTUP_LOG, STARTUP_ERR
    evidence=[]
    if source.is_dir() and not source.is_symlink():
        for p in sorted(source.iterdir()):
            if not p.is_file() or p.is_symlink(): continue
            if not (re.fullmatch(r'chapter-\d{3}\.mp4',p.name) or p.name in (*FILES,RECEIPT,STARTUP_LOG,STARTUP_ERR,'installed.json','capture-failure.json')): continue
            q=target/p.name; shutil.copyfile(p,q)
            original=sha(p); require(sha(q)==original and q.stat().st_size==p.stat().st_size,'Diagnostic copy differs')
            row={'file':p.name,'sha256':original,'bytes':p.stat().st_size}
            if p.suffix=='.mp4':
                try:
                    timing=raw_timings(q); timing_name=p.name+'.pts.json'
                    (target/timing_name).write_text(json.dumps(timing,indent=2,allow_nan=False)+'\n')
                    row.update(timing=timing_name,timingSHA256=sha(target/timing_name),summary={k:v for k,v in timing.items() if k.endswith(('Summary','Error'))})
                except (OSError,ValueError,subprocess.SubprocessError) as exc:
                    row['timingError']=str(exc)
            evidence.append(row)
    (target/'UNVERIFIED.json').write_text(json.dumps({'verified':False,'neverUseAsReceipt':True,
        'reason':'Native recording or strict readback failed; no success or release evidence',
        'identity':identity,'run':os.getenv('GITHUB_RUN_ID'),'attempt':os.getenv('GITHUB_RUN_ATTEMPT'),
        'originals':evidence},indent=2,allow_nan=False)+'\n')


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--source',type=Path,required=True);p.add_argument('--target',type=Path,required=True);p.add_argument('--plan',type=Path,required=True)
    a=p.parse_args();preserve_failure(a.source,a.target,json.loads(a.plan.read_text()))
