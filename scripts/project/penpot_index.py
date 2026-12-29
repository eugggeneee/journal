"""Current-only stable/beta Penpot index; archive contains notes and provenance, never full locators."""
from __future__ import annotations

import argparse
import copy
import base64
import hashlib
import json
import os
import re
import subprocess
import tempfile
import urllib.parse
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT = ROOT / 'design/penpot/index.json'
REPO = 'eugggeneee/journal'
API = 'https://api.github.com/repos/' + REPO
TAG = re.compile(r'^v(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)(?:(?:-beta\.|\.a)[1-9]\d*)?$')
HEX = re.compile(r'^[0-9a-f]{64}$')
SHA = re.compile(r'^[0-9a-f]{40}$')
SEED_TAGS = [f'v1.1.1-beta.{v}' for v in (12, 14, 18, 19, 20, 22, 25)]
SEED_SHA256 = '93b1634979575e8f553e18276cb89ca6950964f472a36431d9cedf5257c4bcb5'
CHANNELS = ('beta', 'stable')
LEGACY_TAG = 'v1.1.1-beta.27'
LEGACY_SHA = 'e300e68e5ebeedf100cb07050d86fbf0c4966f42fca30128f5dc0a620ed29ae9'
LEGACY_PUBLICATION = {'releaseId': 500870294, 'sourceSha': '074e57efe4dab65a1079990cedcba87e7d3ebc8b',
                      'capturesSha256': '7c4eaa4a835ad7655d02b9921931db0ee68bd571a55289bce64867796677d037'}
LEGACY_LOCATOR = {'kind': 'lfs', 'revision': 'dc2bf5183f79fbbcc9cc73922cae4e962935d828',
                  'path': 'design/penpot/Journal-1.1.1-beta.27.penpot',
                  'blob': 'f2ccb55efd90804dd18a8ee699de73f9ec021674'}
MAX_ASSET = 2 * 1024**3


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def version(tag):
    main, _, revision = re.split(r'(-beta\.|\.a)', tag[1:], maxsplit=1) if ('-beta.' in tag or '.a' in tag) else (tag[1:], '', '')
    return (*map(int, main.split('.')), 0 if not revision else int(revision))


def read_json(path):
    def unique(pairs):
        obj = {}
        for k, v in pairs:
            require(k not in obj, f'Duplicate JSON key: {k}')
            obj[k] = v
        return obj
    return json.loads(Path(path).read_bytes(), object_pairs_hook=unique)


def keys(obj, expected):
    require(isinstance(obj, dict) and set(obj) == set(expected.split()), f'Unexpected fields: {obj!r}')


def is_hex(value, pattern):
    return isinstance(value, str) and pattern.fullmatch(value) is not None


def positive(value):
    return type(value) is int and value > 0


def media_url(locator):
    return f'https://github.com/{REPO}/releases/download/{urllib.parse.quote(locator["tag"], safe="")}/{urllib.parse.quote(locator["name"], safe="")}'


def channel_for(tag):
    require(isinstance(tag, str) and TAG.fullmatch(tag), 'Invalid release tag')
    return 'beta' if '-beta.' in tag else 'stable'


def validate_metadata(entry, *, allow_unverified=False):
    require(isinstance(entry, dict), 'Malformed atlas metadata')
    require(is_hex(entry.get('sha256'), HEX) and positive(entry.get('bytes')), 'Invalid atlas digest/size')
    channel_for(entry.get('tag'))
    require(isinstance(entry.get('notes'), str) and bool(entry['notes'].strip()), 'Changelog required')
    p = entry.get('publication')
    if p is None:
        require(allow_unverified, 'Missing published-release proof')
    else:
        keys(p, 'releaseId sourceSha capturesSha256')
        require(positive(p['releaseId']) and is_hex(p['sourceSha'], SHA) and is_hex(p['capturesSha256'], HEX),
                'Invalid release proof')


def archived(atlas):
    return {k: v for k, v in atlas.items() if k != 'storage'}


def validate_atlas(entry, name):
    keys(entry, 'tag sha256 bytes publication notes storage')
    validate_metadata(entry)
    require(channel_for(entry['tag']) == name, 'Atlas belongs to another channel')
    s = entry['storage']
    require(isinstance(s, dict), 'Malformed storage')
    if s.get('kind') == 'lfs':
        # The only grandfathered full repo path is the currently verified beta.27,
        # until the next complete beta (including any requested supplements).
        require(entry['tag'] == LEGACY_TAG and entry['sha256'] == LEGACY_SHA
                and entry['bytes'] == 1077868894 and s == LEGACY_LOCATOR
                and entry['publication'] == LEGACY_PUBLICATION,
                'Only the current grandfathered beta payload may use Git LFS')
    elif s.get('kind') == 'release-asset':
        keys(s, 'kind releaseId assetId tag name')
        require(positive(s['releaseId']) and positive(s['assetId']), 'Invalid asset IDs')
        require(s['tag'] == 'media/penpot/' + entry['sha256'], 'Wrong content-addressed media tag')
        require(s['name'] == entry['sha256'] + '.penpot' and entry['bytes'] < MAX_ASSET,
                'Wrong media asset name/size')
    else:
        raise ValueError('New full atlases cannot enter Git or LFS')


def validate(index):
    keys(index, 'schema repository channels archive')
    require(type(index['schema']) is int and index['schema'] == 2 and index['repository'] == REPO,
            'Wrong schema/repository')
    keys(index['channels'], 'beta stable')
    history = index['archive']
    require(isinstance(history, list), 'Malformed archive')
    tags = set()
    for i, e in enumerate(history):
        keys(e, 'tag sha256 bytes publication notes')
        validate_metadata(e, allow_unverified=i < len(SEED_TAGS))
        require(e['tag'] not in tags, 'Duplicate historical version')
        tags.add(e['tag'])
    seed = history[:len(SEED_TAGS)]
    require([e['tag'] for e in seed] == SEED_TAGS, 'Historical changelog seed missing/reordered')
    require(digest(json.dumps(seed, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode()) == SEED_SHA256,
            'Historical changelog seed changed')
    for name in CHANNELS:
        current = index['channels'][name]
        history_versions = [e for e in history if channel_for(e['tag']) == name]
        require(current is not None or not history_versions, 'Current channel cannot vanish')
        if current is None:
            continue
        validate_atlas(current, name)
        require(current['tag'] not in tags, 'A version cannot be both archived and current')
        require(all(version(e['tag']) < version(current['tag']) for e in history_versions),
                'Channel cannot move behind an archived version')
    for i, a in enumerate(history):
        preceding = [e for e in history[:i] if channel_for(e['tag']) == channel_for(a['tag'])]
        require(all(version(e['tag']) < version(a['tag']) for e in preceding), 'History moved backwards')
    a, b = [index['channels'][c] for c in CHANNELS]
    if a and b and a['sha256'] == b['sha256']:
        require(a['bytes'] == b['bytes'] and a['storage'] == b['storage'], 'One digest has conflicting storage')
    return index


def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT, stderr=subprocess.PIPE)


def proof_path(entry):
    if entry['storage']['kind'] == 'lfs':
        return 'design/penpot/Journal-1.1.1-beta.27-captures.json'
    return 'design/penpot/proofs/' + entry['publication']['capturesSha256'] + '.json'


def verify_git(index, ref='HEAD'):
    validate(index)
    expected, proofs, release_proofs = {}, set(), set()
    for entry in index['channels'].values():
        if not entry:
            continue
        path = proof_path(entry)
        proof = git('show', f'{ref}:{path}')
        require(digest(proof) == entry['publication']['capturesSha256'], 'Current capture proof bytes changed')
        proofs.add(path)
        if entry['tag']==LEGACY_TAG and entry['storage']['kind']=='release-asset':
            from penpot_beta27_promote import validate_cap
            validate_cap(json.loads(proof),entry)
        if entry['storage']['kind'] == 'lfs':
            loc = entry['storage']
            release_proofs.add('design/penpot/Journal-1.1.1-beta.27-release.json')
            blob = git('rev-parse', f'{ref}:{loc["path"]}').decode().strip()
            require(blob == loc['blob'], f'Current atlas pointer changed: {loc["path"]}')
            data = git('show', f'{ref}:{loc["path"]}')
            pointer = f'version https://git-lfs.github.com/spec/v1\noid sha256:{entry["sha256"]}\nsize {entry["bytes"]}\n'.encode()
            require(data == pointer, f'Invalid current LFS pointer: {loc["path"]}')
            expected[loc['path']] = blob
    tracked = git('ls-tree', '-r', '--name-only', ref, '--', 'design/penpot').decode().splitlines()
    require({p for p in tracked if p.endswith('.penpot')} == expected.keys(),
            'Obsolete full Penpot paths still tracked or current path missing')
    have_proofs = {p for p in tracked if p.endswith('-captures.json') or p.startswith('design/penpot/proofs/')}
    require(have_proofs == proofs, 'Obsolete, missing or unexpected capture manifests')
    require({p for p in tracked if p.endswith('-release.json')} == release_proofs,
            'Obsolete, missing or unexpected release manifests')
    return index


def public_json(path):
    require(path.startswith('/') and '\\' not in path, 'Unsafe API path')
    req = urllib.request.Request(API + path, headers={'Accept': 'application/vnd.github+json', 'User-Agent': 'journal-penpot-proof'})
    with urllib.request.urlopen(req, timeout=30) as response:
        return json.load(response)


def resolve_tag(tag, api=public_json):
    obj = api('/git/ref/tags/' + urllib.parse.quote(tag, safe=''))['object']
    seen = set()
    while obj['type'] == 'tag':
        require(is_hex(obj['sha'], SHA) and obj['sha'] not in seen and len(seen) < 8, 'Invalid annotated tag')
        seen.add(obj['sha'])
        obj = api('/git/tags/' + obj['sha'])['object']
    require(obj['type'] == 'commit' and is_hex(obj['sha'], SHA), 'Tag does not resolve to a commit')
    return obj['sha']


def verify_public_release(entry, api=public_json):
    publication = entry['publication']
    require(publication is not None, 'No published-release proof')
    r = api('/releases/' + str(publication['releaseId']))
    require(r['id'] == publication['releaseId'] and r['tag_name'] == entry['tag'] and r['draft'] is False and bool(r.get('published_at'))
            and r['prerelease'] == ('-beta.' in entry['tag']), 'App release metadata mismatch')
    require(resolve_tag(entry['tag'], api) == publication['sourceSha'], 'App release source mismatch')
    expected = {f'Journal-{entry["tag"]}-android.apk', f'Journal-{entry["tag"]}-ios.ipa'}
    binaries = [a for a in r['assets'] if a['name'] in expected]
    historic = (entry['tag'], publication['sourceSha'], publication['releaseId']) == (
        'v1.1.0', '007c3efcec2b79f11f93aa5964d01253cf65dcfd', 478713749)
    require((historic or len(r['assets']) == 2) and len(binaries) == 2 and {a['name'] for a in binaries} == expected
            and all(a.get('state') == 'uploaded' and positive(a.get('size')) and is_hex((a.get('digest') or '').removeprefix('sha256:'), HEX) and (a.get('digest') or '').startswith('sha256:') for a in binaries), 'Missing or unverifiable published APK/IPA')
    if entry['tag']==LEGACY_TAG:
        require(publication['releaseId']==500870294 and publication['sourceSha']==LEGACY_PUBLICATION['sourceSha']
                and {a['name']:(a['size'],a['digest']) for a in binaries}=={
                    'Journal-v1.1.1-beta.27-android.apk':(67840402,'sha256:94ac59c0dc27e394bef78e4afc6b357ffe3f1aa90eec595e84db5b38f04d198f'),
                    'Journal-v1.1.1-beta.27-ios.ipa':(109309766,'sha256:9ded7b7fa87d644510e08c9e2b8f10d8b8f538ce230c6f18ee9574c3187fae47')},
                'Exact beta.27 published binary metadata differs')
    if historic:
        # Only the actual preserved stable APK/IPA are sources. Its old extras
        # stay untouched; none can act as native capture evidence.
        require({a['name']: (a['size'], a['digest']) for a in binaries} == {
            'Journal-v1.1.0-android.apk': (62778374, 'sha256:b8d2bf1a11c9b75cf041890c0eebcbb78b915aaf5a722613dd8f7949251af2c2'),
            'Journal-v1.1.0-ios.ipa': (47409016, 'sha256:d5f7b293237c4044a42b491f88b7d7633a180809a6d2f9d0fb5c8fb9ed20594e'),
        }, 'Pinned historical stable binary metadata differs')



def verify_public_asset(hash_, obj, api=public_json, opener=urllib.request.urlopen):
    s = obj['storage']
    require(s['kind'] == 'release-asset', 'Not a public media asset')
    r = api('/releases/' + str(s['releaseId']))
    require(r['id'] == s['releaseId'] and r['tag_name'] == s['tag'] and r['draft'] is False and r['prerelease'] is True and bool(r.get('published_at')), 'Wrong media release namespace/status')
    a = [a for a in r['assets'] if a['id'] == s['assetId']]
    require(len(a) == 1 and len(r['assets']) == 1, 'Missing/duplicate media asset ID or unexpected asset')
    a = a[0]
    expected_url = media_url(s)
    # GitHub may represent slashes in release tags literally rather than escaped.
    require(a['name'] == s['name'] and a.get('state') == 'uploaded' and a['size'] == obj['bytes'] and a.get('digest') == 'sha256:' + hash_
            and urllib.parse.unquote(a['browser_download_url']) == urllib.parse.unquote(expected_url), 'Asset metadata mismatch')
    req = urllib.request.Request(expected_url, headers={'User-Agent': 'journal-penpot-proof'})
    sha, count = hashlib.sha256(), 0
    with opener(req, timeout=60) as response:
        while chunk := response.read(1024 * 1024):
            count += len(chunk)
            require(count <= obj['bytes'], 'Media exceeds expected length')
            sha.update(chunk)
    require(count == obj['bytes'] and sha.hexdigest() == hash_, 'Signed-out media SHA/size mismatch')


def verify_capture_manifest(entry, path):
    p = entry['publication']
    require(digest(path.read_bytes()) == p['capturesSha256'], 'Capture manifest SHA mismatch')
    cap = read_json(path)
    identity = cap.get('identity', {})
    require(cap.get('schema') == 'journal-penpot-app-widget-current-v1' and cap.get('basePages') == 0,
            'New atlas must be current-only, not an appended historical export')
    require(identity.get('source') == p['sourceSha'] and identity.get('tag') == entry['tag'],
            'Capture source/tag mismatch')
    require(positive(cap.get('nativeImageCount')) and positive(cap.get('newPages')), 'Missing native coverage counts')
    if (entry['tag'], p['sourceSha']) == ('v1.1.0', '007c3efcec2b79f11f93aa5964d01253cf65dcfd'):
        require(cap.get('widgetStatus') == 'not-present-at-released-source' and type(cap.get('widgetImageCount')) is int
                and cap['widgetImageCount'] == 0 and cap.get('profileCoverage') == ['portrait', 'android'],
                'Exact historical stable must declare its actual portrait-only/no-widget coverage')
    else:
        require(cap.get('widgetStatus') == 'verified' and positive(cap.get('widgetImageCount'))
                and cap.get('profileCoverage') == ['portrait', 'android', 'iphone', 'ipad', 'pixel', 'tablet'],
                'Incomplete native app/widget coverage')
    require(cap.get('outputSHA256') == entry['sha256'] and cap.get('outputBytes') == entry['bytes'],
            'Capture archive SHA/size mismatch')


def verify_handoff(entry, channel, run, path, get=None):
    """Authenticate and stream the exact successful workflow ZIP before public media readback."""
    from owner_artifact import run_receipt, extract, sha256
    if get is None:
        def get(route):
            return json.loads(subprocess.check_output(['gh', 'api', f'repos/{REPO}/{route}']))
    event, artifact = run_receipt(get, REPO, run, '.github/workflows/screenshots.yml',
                                  'penpot-current-handoff', 'Актуальный Penpot',
                                  'Сохранить только полный текущий атлас')
    require(event.get('event') == 'workflow_dispatch' and event.get('head_branch') == 'main',
            'Only exact trusted main release-gallery dispatch accepted')
    jobs = get(f'actions/runs/{run}/jobs?filter=latest&per_page=100')['jobs']
    matched = [j for j in jobs if j['name'] == 'Актуальный Penpot']
    require(len(matched) == 1 and any(step.get('name') == 'Собрать и независимо сверить текущий Penpot'
                                     and step.get('conclusion') == 'success' for step in matched[0].get('steps', [])),
            'Missing successful independent verification')
    with tempfile.TemporaryDirectory(prefix='current-penpot-readback-') as tmp:
        out = Path(tmp) / 'handoff'
        extract(path, artifact, out, set(), {'proof.json', 'captures.json', 'current.penpot'})
        proof = read_json(out / 'proof.json')
        publication = entry['publication']
        require(proof.get('schema') == 'journal-current-penpot-proof-v1' and proof.get('channel') == channel
                and proof.get('tag') == entry['tag'] and proof.get('source') == publication['sourceSha']
                and proof.get('recipe') == event['head_sha'] and proof.get('run') == run
                and proof.get('releaseId') == publication['releaseId'] and proof.get('notes') == entry['notes']
                and proof.get('atlasSHA256') == entry['sha256'] and proof.get('atlasBytes') == entry['bytes']
                and proof.get('capturesSHA256') == publication['capturesSha256'],
                'Workflow proof differs from proposed channel/current release or archive')
        require(sha256(out / 'current.penpot') == entry['sha256']
                and (out / 'current.penpot').stat().st_size == entry['bytes'],
                'Workflow Penpot payload differs from index candidate')
        verify_capture_manifest(entry, out / 'captures.json')
        cap = read_json(out / 'captures.json')
        require(proof.get('profiles') == cap['profileCoverage'] and proof.get('widgetStatus') == cap['widgetStatus'],
                'Workflow coverage proof differs')
        return (out / 'captures.json').read_bytes()


def extend(old, candidate):
    validate(old)
    keys(candidate, 'channel atlas')
    name, current = candidate['channel'], candidate['atlas']
    require(name in CHANNELS, 'Unknown channel')
    validate_atlas(current, name)
    require(current['storage']['kind'] == 'release-asset', 'New media must not create another Git/LFS blob')
    previous = old['channels'][name]
    if previous and previous['tag'] == current['tag']:
        require(previous == current, 'Same-version atlas must be identical; no silent replacement')
        return old
    if previous:
        require(version(current['tag']) > version(previous['tag']), 'Refuse older version or channel rollback')
    new = json.loads(json.dumps(old))
    if previous:
        new['archive'].append(archived(previous))
    new['channels'][name] = current
    return validate(new)


def same_tag_consolidation(before, after):
    return bool(before and after and before['tag']==after['tag']==LEGACY_TAG
                and before['storage']==LEGACY_LOCATOR and before['sha256']==LEGACY_SHA
                and before['publication']==LEGACY_PUBLICATION and after['storage']['kind']=='release-asset'
                and after['publication']['releaseId']==LEGACY_PUBLICATION['releaseId']
                and after['publication']['sourceSha']==LEGACY_PUBLICATION['sourceSha']
                and after['notes']==before['notes'] and after['sha256']!=before['sha256']
                and after['publication']['capturesSha256']!=before['publication']['capturesSha256'])


def extend_consolidated(old,candidate):
    validate(old)
    keys(candidate,'channel atlas')
    require(candidate['channel']=='beta','Only grandfathered beta.27 is eligible')
    result=copy.deepcopy(old)
    atlas=candidate['atlas']
    validate_atlas(atlas,'beta')
    require(same_tag_consolidation(old['channels']['beta'],atlas),
            'Only exact grandfathered beta.27 may be consolidated once')
    result['channels']['beta']=atlas
    return validate(result)


def verify_consolidation_handoff(entry,run,path,get=None):
    from owner_artifact import run_receipt,extract,sha256
    from penpot_beta27_promote import WORKFLOW,ARTIFACT,JOB,STEP,UPLOAD,validate_cap
    if get is None:
        def get(route):
            return json.loads(subprocess.check_output(['gh','api',f'repos/{REPO}/{route}']))
    event,artifact=run_receipt(get,REPO,run,WORKFLOW,ARTIFACT,JOB,UPLOAD)
    require(event.get('event')=='workflow_dispatch' and event.get('head_branch')=='main','Wrong trusted main consolidation event')
    jobs=get(f'actions/runs/{run}/jobs?filter=latest&per_page=100')['jobs']
    matched=[j for j in jobs if j['name']==JOB]
    require(len(matched)==1 and all(any(s.get('name')==name and s.get('conclusion')=='success'
                 for s in matched[0]['steps']) for name in (STEP,'Запечатать точный результат и текущую базу')),
            'Missing native independent replay and seal')
    with tempfile.TemporaryDirectory(prefix='single-beta27-handoff-') as tmp:
        out=Path(tmp)/'handoff'
        extract(path,artifact,out,set(),{'proof.json','captures.json','current.penpot'})
        proof=read_json(out/'proof.json');raw=(out/'captures.json').read_bytes()
        p=entry['publication']
        require(proof==dict(schema='journal-beta27-single-handoff-v1',channel='beta',tag=LEGACY_TAG,
                           source=p['sourceSha'],recipe=event['head_sha'],run=run,releaseId=p['releaseId'],
                           atlasSHA256=entry['sha256'],atlasBytes=entry['bytes'],capturesSHA256=p['capturesSha256']),
                'Wrong sealed run/asset identity')
        require(digest(raw)==p['capturesSha256'] and sha256(out/'current.penpot')==entry['sha256']
                and (out/'current.penpot').stat().st_size==entry['bytes'],'Verified workflow bytes differ')
        primary=git('show','HEAD:design/penpot/Journal-1.1.1-beta.27-captures.json')
        validate_cap(read_json(out/'captures.json'),entry,primary_raw=primary)
        return raw


def verify_history(old, updated):
    validate(old)
    validate(updated)
    advanced = []
    for name in CHANNELS:
        before, after = old['channels'][name], updated['channels'][name]
        if before == after:
            continue
        require(after is not None, 'Current channel removed')
        if before and same_tag_consolidation(before,after):
            require(name=='beta','Wrong same-tag consolidation channel')
            continue
        if before:
            require(version(after['tag']) > version(before['tag']), 'Current channel moved backwards')
            advanced.append(archived(before))
    require(updated['archive'][:len(old['archive'])] == old['archive'],
            'Previous changelog deleted, changed or reordered')
    delta = updated['archive'][len(old['archive']):]
    require(sorted(delta, key=lambda a: a['tag']) == sorted(advanced, key=lambda a: a['tag']),
            'Archive must contain metadata of replaced current channels only')


def retirement_plan(old, updated):
    """Report only superseded payloads, with no automatic deletion."""
    verify_history(old, updated)
    active_hashes = {e['sha256'] for e in updated['channels'].values() if e}
    seen, retired = set(), []
    for e in old['channels'].values():
        if e and e['sha256'] not in active_hashes and e['sha256'] not in seen:
            seen.add(e['sha256'])
            retired.append({'tag': e['tag'], 'sha256': e['sha256'], 'bytes': e['bytes'],
                            'storage': e['storage']})
    return retired


def latest_published(channel, api=public_json):
    """Find latest actual app tag; media prereleases and drafts are excluded."""
    candidates = []
    for page in range(1, 1001):
        batch = api(f'/releases?per_page=100&page={page}')
        require(isinstance(batch, list) and len(batch) <= 100, 'Malformed release list')
        for r in batch:
            tag = r.get('tag_name')
            if not isinstance(tag, str) or not TAG.fullmatch(tag) or channel_for(tag) != channel:
                continue
            if r.get('draft') is False and r.get('published_at') and r.get('prerelease') == (channel == 'beta'):
                candidates.append(tag)
        if len(batch) < 100:
            break
    else:
        raise ValueError('Release pagination limit')
    require(candidates and len(candidates) == len(set(candidates)), 'No unambiguous published channel')
    return max(candidates, key=version)


def commit_index(path, expected, updated, *, proof=None):
    # O_EXCL serializes competing local writers; CAS also rejects stale plans.
    lock = path.with_suffix(path.suffix + '.lock')
    fd = os.open(lock, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
    temp = None
    created_proof = None
    committed = False
    try:
        require(digest(path.read_bytes()) == expected, 'Index changed since approval; retry against current index')
        before = read_json(path)
        verify_history(before, updated)
        if proof is not None:
            changed = [e for c,e in updated['channels'].items() if e != before['channels'][c]]
            require(len(changed) == 1 and changed[0] is not None and
                    digest(proof) == changed[0]['publication']['capturesSha256'],
                    'Local proof does not bind replaced channel')
            folder = path.parent / 'proofs'
            folder.mkdir(exist_ok=True)
            require(folder.is_dir() and not folder.is_symlink(), 'Unsafe proof directory')
            dest = folder / (digest(proof) + '.json')
            if dest.exists():
                require(dest.is_file() and not dest.is_symlink() and dest.read_bytes() == proof,
                        'Conflicting content-addressed proof')
            else:
                with tempfile.NamedTemporaryFile(dir=folder, delete=False) as proof_tmp:
                    candidate = Path(proof_tmp.name)
                    proof_tmp.write(proof)
                    proof_tmp.flush()
                    os.fsync(proof_tmp.fileno())
                try:
                    os.chmod(candidate, 0o644)
                    os.link(candidate, dest)
                    created_proof = dest
                finally:
                    candidate.unlink(missing_ok=True)
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as out:
            temp = Path(out.name)
            out.write((json.dumps(updated, ensure_ascii=False, indent=2) + '\n').encode())
            out.flush()
            os.fsync(out.fileno())
        os.chmod(temp, 0o644)
        os.replace(temp, path)
        committed = True
    finally:
        if created_proof and not committed:
            created_proof.unlink(missing_ok=True)
        os.close(fd)
        if temp is not None and temp.exists():
            temp.unlink()
        lock.unlink()


def current_public_index(raw, api=public_json):
    data = api('/contents/design/penpot/index.json?ref=main')
    require(data.get('type') == 'file' and data.get('encoding') == 'base64'
            and base64.b64decode(data.get('content', '').encode(), validate=False) == raw,
            'Local index is not the publicly readable current main index')


def verify_previous_public_index(raw, revision, api=public_json):
    """Reject fabricated predecessors and require a public main ancestor."""
    require(is_hex(revision, SHA), 'Previous revision must be an exact commit')
    obj = api('/contents/design/penpot/index.json?ref=' + revision)
    require(obj.get('type') == 'file' and obj.get('encoding') == 'base64'
            and base64.b64decode(obj.get('content', '').encode(), validate=False) == raw,
            'Previous index was not the exact public commit content')
    main = api('/git/ref/heads/main')['object']
    require(main.get('type') == 'commit' and is_hex(main.get('sha'), SHA), 'Invalid public main')
    compare = api('/compare/' + revision + '...' + main['sha'])
    require(compare.get('status') == 'ahead' and compare.get('merge_base_commit', {}).get('sha') == revision,
            'Previous index revision is not a public main ancestor')
    return json.loads(raw)


def retire_verified(old, updated, raw, api=public_json, delete=None):
    """Owner-only explicit finalization after the exact replacement was published.
    Never mutate app releases or Git tags, never delete before current public readback.
    """
    plan = retirement_plan(old, updated)
    current_public_index(raw, api)
    for entry in updated['channels'].values():
        if entry and entry['storage']['kind'] == 'release-asset':
            verify_public_release(entry, api)
            verify_public_asset(entry['sha256'], entry, api)
    for row in plan:
        s = row['storage']
        if s['kind'] != 'release-asset':
            continue  # Retired LFS pointer is removed in the owner-reviewed tree, never historical Git.
        current_public_index(raw, api)
        r = api('/releases/' + str(s['releaseId']))
        require(r.get('id') == s['releaseId'] and r.get('tag_name') == s['tag']
                and r.get('prerelease') is True and r.get('draft') is False,
                'Refusing to retire a non-media release')
        assets = r.get('assets')
        if assets == []:
            # Idempotent previous completed deletion, preserve metadata only.
            continue
        require(isinstance(assets, list) and len(assets) == 1, 'Unexpected additional media release assets')
        asset = assets[0]
        require(asset.get('id') == s['assetId'] and asset.get('name') == s['name']
                and asset.get('state') == 'uploaded' and asset.get('size') == row['bytes']
                and asset.get('digest') == 'sha256:' + row['sha256'],
                'Refusing to retire modified or foreign media bytes')
        require(delete is not None, 'Explicit owner deletion callback required')
        delete(s['assetId'])
        after = api('/releases/' + str(s['releaseId']))
        require(after.get('id') == s['releaseId'] and after.get('tag_name') == s['tag']
                and after.get('assets') == [], 'Retirement not independently verified')
    return plan


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--index', type=Path, default=DEFAULT)
    commands = p.add_subparsers(dest='command', required=True)
    check = commands.add_parser('check')
    check.add_argument('--ref', default='HEAD')
    check.add_argument('--previous-index', type=Path, help='Owner-reviewed previous index for changelog comparison')
    add = commands.add_parser('replace')
    add.add_argument('candidate', type=Path)
    add.add_argument('--expected-index-sha256', required=True)
    add.add_argument('--run', type=int, required=True)
    add.add_argument('--handoff-zip', type=Path, required=True)
    single=commands.add_parser('replace-consolidated-beta27')
    single.add_argument('candidate',type=Path)
    single.add_argument('--expected-index-sha256',required=True)
    single.add_argument('--run',type=int,required=True)
    single.add_argument('--handoff-zip',type=Path,required=True)
    retire = commands.add_parser('retire-plan')
    retire.add_argument('previous_index', type=Path)
    retire.add_argument('--previous-revision', required=True)
    apply_retire = commands.add_parser('retire')
    apply_retire.add_argument('previous_index', type=Path)
    apply_retire.add_argument('--previous-revision', required=True)
    apply_retire.add_argument('--confirm-index-sha256', required=True)
    args = p.parse_args()
    old = read_json(args.index)
    if args.command == 'check':
        verify_git(old, args.ref)
        if args.previous_index:
            verify_history(read_json(args.previous_index), old)
        print(f'{len(old["archive"])} changelog entries, '
              f'{sum(x is not None for x in old["channels"].values())} current channel atlases')
        return
    if args.command == 'retire':
        from owner_artifact import owner_account
        require(os.environ.get('GITHUB_ACTIONS') != 'true', 'Retirement requires explicit local owner review')
        raw = args.index.read_bytes()
        require(digest(raw) == args.confirm_index_sha256, 'Stale current index confirmation')
        owner_account(REPO)
        verify_git(old)
        def delete(asset):
            subprocess.run(['gh', 'api', '--method', 'DELETE', f'repos/{REPO}/releases/assets/{asset}'], check=True)
        print(json.dumps(retire_verified(verify_previous_public_index(args.previous_index.read_bytes(), args.previous_revision),
                                         old, raw, delete=delete), indent=2))
        return
    if args.command == 'retire-plan':
        # Report candidates only after actual current public assets have been
        # independently read back. Never delete GitHub assets or tags here.
        current_public_index(args.index.read_bytes())
        for entry in old['channels'].values():
            if entry and entry['storage']['kind'] == 'release-asset':
                verify_public_release(entry)
                verify_public_asset(entry['sha256'], entry)
        print(json.dumps(retirement_plan(verify_previous_public_index(args.previous_index.read_bytes(), args.previous_revision), old), indent=2))
        return
    require(os.environ.get('GITHUB_ACTIONS') != 'true', 'Index application requires local owner review')
    candidate = read_json(args.candidate)
    migrating=args.command=='replace-consolidated-beta27'
    if migrating:
        from owner_artifact import owner_account
        owner_account(REPO)
    updated = extend_consolidated(old,candidate) if migrating else extend(old, candidate)
    require(digest(args.index.read_bytes()) == args.expected_index_sha256, 'Stale index SHA')
    verify_git(old)
    entry, channel = candidate['atlas'], candidate['channel']
    proof = (verify_consolidation_handoff(entry,args.run,args.handoff_zip) if migrating else
             verify_handoff(entry, channel, args.run, args.handoff_zip))
    verify_public_release(entry)
    verify_public_asset(entry['sha256'], entry)
    require(latest_published(channel) == entry['tag'], 'Atlas is not the latest published version')
    if updated != old:
        commit_index(args.index, args.expected_index_sha256, updated, proof=proof)
    print('Verified signed-out current atlas and published release; local index ready for owner review.')


if __name__ == '__main__':
    main()
