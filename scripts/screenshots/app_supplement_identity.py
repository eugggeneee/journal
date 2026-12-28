"""One-off published beta.27 variant capture namespace, never a public gallery."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
from pathlib import Path

TAG='v1.1.1-beta.27'
SOURCE='074e57efe4dab65a1079990cedcba87e7d3ebc8b'
RELEASE_ID=500870294
ASSETS={
 'Journal-v1.1.1-beta.27-android.apk':'sha256:94ac59c0dc27e394bef78e4afc6b357ffe3f1aa90eec595e84db5b38f04d198f',
 'Journal-v1.1.1-beta.27-ios.ipa':'sha256:9ded7b7fa87d644510e08c9e2b8f10d8b8f538ce230c6f18ee9574c3187fae47',
}
ENV='JOURNAL_APP_SUPPLEMENT_SHARD'


def require(value,message):
    if not value: raise ValueError(message)


def sha(value):
    return hashlib.sha256(json.dumps(value,ensure_ascii=False,sort_keys=True,separators=(',',':'),allow_nan=False).encode()).hexdigest()


def shard():
    value=os.environ.get(ENV)
    if value is None:return None
    require(re.fullmatch(r'[0-4]',value) is not None,'Invalid isolated app supplement shard')
    return int(value)


def scene_set(shard_id):
    from app_home_supplement import required
    paths=sorted(required(shard_id))
    require(paths and len(paths)==len(set(paths)) and all(re.fullmatch(r'(light|dark)/[a-zA-Z0-9-]+\.png',x) for x in paths),'Invalid supplement registry')
    require(len(paths)==(148 if shard_id==0 else 196) and
            {x[6:] for x in paths if x.startswith('light/')}=={x[5:] for x in paths if x.startswith('dark/')} and
            not any(re.search(r'widget|launcher|springboard|lock-screen',x,re.I) for x in paths),'Wrong exact app-only supplementary scene inventory')
    return paths


def key(recipe, shard_id):
    require(re.fullmatch(r'[0-9a-f]{40}',recipe) is not None and type(shard_id) is int and 0<=shard_id<5,'Invalid supplement recipe/shard')
    return sha(dict(schema='journal-app-motif-supplement-v1',tag=TAG,source=SOURCE,recipe=recipe,releaseId=RELEASE_ID,assets=ASSETS,shard=shard_id,sceneSetSha256=sha(scene_set(shard_id))))


def scope(tag,source,recipe,release_key,profile,smoke):
    n=shard()
    if n is None:return None
    require(tag==TAG and source==SOURCE and profile in ('portrait','android') and not smoke and release_key==key(recipe,n),'Wrong isolated published beta.27 app capture identity')
    return f'motif-supplement-{n}'


def proof_fields(app:Path):
    n=shard()
    if n is None:return {}
    from app_home_supplement import fixture_sha256
    return dict(supplementShard=n,supplementSceneSetSha256=sha(scene_set(n)),supplementFixtureSha256=fixture_sha256(app,n))


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--recipe',required=True);p.add_argument('--shard',required=True,type=int)
    a=p.parse_args();print(key(a.recipe,a.shard))

if __name__=='__main__':main()
