"""Validate the Penpot catalogue; append owner-reviewed, read-back media receipts."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import tempfile
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT = ROOT / 'design/penpot/index.json'
REPO = 'eugggeneee/journal'
API = 'https://api.github.com/repos/' + REPO
TAG = re.compile(r'^v(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)(?:(?:-beta\.|\.a)[1-9]\d*)?$')
HEX = re.compile(r'^[0-9a-f]{64}$')
SHA = re.compile(r'^[0-9a-f]{40}$')
BASE = 'dc2bf5183f79fbbcc9cc73922cae4e962935d828'
SEED_ENTRIES = [f'v1.1.1-beta.{v}/primary' for v in (12, 14, 18, 19, 20, 22, 25, 27)]
SEED_SHA256 = 'f54f2085e5950488cdbae23cd14068df8adc22fd3cea3e8cc667ada20a7eea10'
KINDS = {'primary', 'app-variations', 'widget-variations'}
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


def validate(index):
    keys(index, 'schema repository objects entries channels')
    require(type(index['schema']) is int and index['schema'] == 1 and index['repository'] == REPO, 'Wrong schema/repository')
    objects, entries, channels = index['objects'], index['entries'], index['channels']
    require(isinstance(objects, dict) and isinstance(entries, list), 'Malformed catalogue')
    keys(channels, 'beta stable')
    for hash_, obj in objects.items():
        require(is_hex(hash_, HEX), 'Invalid object SHA256')
        keys(obj, 'bytes storage')
        require(positive(obj['bytes']), 'Invalid object bytes')
        s = obj['storage']
        require(isinstance(s, dict), 'Malformed storage')
        if s.get('kind') in ('git', 'lfs'):
            keys(s, 'kind revision path blob')
            require(is_hex(s['revision'], SHA) and is_hex(s['blob'], SHA), 'Malformed Git locator')
            require(bool(re.fullmatch(r'design/penpot/[A-Za-z0-9_.-]+\.penpot', s['path'])), 'Unsafe Git path')
        elif s.get('kind') == 'release-asset':
            keys(s, 'kind releaseId assetId tag name')
            require(positive(s['releaseId']) and positive(s['assetId']), 'Invalid asset IDs')
            require(s['tag'] == 'media/penpot/' + hash_, 'Wrong content-addressed media tag')
            require(s['name'] == hash_ + '.penpot' and obj['bytes'] < MAX_ASSET, 'Wrong media asset name/size')
        else:
            raise ValueError('Unknown storage kind')
    ids, used, primary = {}, set(), {'beta': [], 'stable': []}
    for e in entries:
        keys(e, 'id tag kind object publication')
        require(is_hex(e['object'], HEX) and e['object'] in objects, 'Missing content object')
        require(e['kind'] in KINDS and isinstance(e['tag'], str) and TAG.fullmatch(e['tag']), 'Malformed atlas tag/kind')
        require(e['id'] == f'{e["tag"]}/{e["kind"]}' and e['id'] not in ids, 'Duplicate/wrong entry ID')
        if e['publication'] is not None:
            p = e['publication']
            keys(p, 'releaseId sourceSha capturesSha256')
            require(positive(p['releaseId']) and is_hex(p['sourceSha'], SHA) and is_hex(p['capturesSha256'], HEX), 'Invalid release proof')
            if e['kind'] == 'primary':
                primary['beta' if '-beta.' in e['tag'] else 'stable'].append(e)
        else:
            require(objects[e['object']]['storage']['kind'] in ('lfs', 'git') and e['kind'] == 'primary', 'Unverified entry only allowed for legacy Git objects')
        ids[e['id']] = e
        used.add(e['object'])
    require(used == set(objects), 'Unreferenced object')
    seed = entries[:len(SEED_ENTRIES)]
    require([e['id'] for e in seed] == SEED_ENTRIES, 'Historical seed entries missing/reordered')
    anchor = {'entries': seed, 'objects': {e['object']: objects[e['object']] for e in seed}}
    require(digest(json.dumps(anchor, sort_keys=True, separators=(',', ':')).encode()) == SEED_SHA256, 'Historical seed metadata changed')
    for channel, eligible in primary.items():
        expected = max(eligible, key=lambda x: version(x['tag']))['id'] if eligible else None
        require(channels[channel] == expected, f'{channel} must identify highest verified primary version')
    for e in entries:
        if e['kind'] != 'primary':
            parent = ids.get(e['tag'] + '/primary')
            require(parent and parent['publication'] and e['publication'], 'Companion without verified primary')
            require(all(parent['publication'][k] == e['publication'][k] for k in ('releaseId', 'sourceSha')), 'Companion release mismatch')
    return index


def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT, stderr=subprocess.PIPE)


def verify_git(index, ref='HEAD'):
    validate(index)
    for hash_, obj in index['objects'].items():
        s = obj['storage']
        if s['kind'] not in ('git', 'lfs'):
            continue
        # Current tree must retain the exact historical blob. CI uses shallow checkout;
        # the immutable revision is recorded for historical recovery rather than fetched.
        blob = git('rev-parse', f'{ref}:{s["path"]}').decode().strip()
        require(blob == s['blob'], f'Historical object changed: {s["path"]}')
        data = git('show', f'{ref}:{s["path"]}')
        if s['kind'] == 'lfs':
            expected = f'version https://git-lfs.github.com/spec/v1\noid sha256:{hash_}\nsize {obj["bytes"]}\n'.encode()
            require(data == expected, f'Invalid LFS pointer: {s["path"]}')
        else:
            require(len(data) == obj['bytes'] and digest(data) == hash_, f'Git archive hash mismatch: {s["path"]}')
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
    require(len(binaries) == 2 and {a['name'] for a in binaries} == expected
            and all(a.get('state') == 'uploaded' and positive(a.get('size')) and is_hex((a.get('digest') or '').removeprefix('sha256:'), HEX) and (a.get('digest') or '').startswith('sha256:') for a in binaries), 'Missing or unverifiable published APK/IPA')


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


def verify_capture_manifest(entry, obj, path):
    p = entry['publication']
    require(digest(path.read_bytes()) == p['capturesSha256'], 'Capture manifest SHA mismatch')
    cap = read_json(path)
    schema, identity = cap.get('schema'), cap.get('identity', {})
    if entry['kind'] == 'primary':
        require(schema == 'journal-penpot-app-widget-append-v2', 'Unknown primary capture schema')
        require(identity.get('source') == p['sourceSha'] and identity.get('tag') == entry['tag'], 'Capture source/tag mismatch')
        require(positive(cap.get('nativeImageCount')) and positive(cap.get('widgetImageCount')) and positive(cap.get('newPages')), 'Missing native coverage counts')
        sha, size = cap.get('outputSHA256'), cap.get('outputBytes')
    else:
        require(schema == 'journal-penpot-motif-companion-v1', 'Unknown companion capture schema')
        require(cap.get('kind') == {'app-variations': 'app', 'widget-variations': 'widgets'}[entry['kind']], 'Companion kind mismatch')
        require(identity.get('sourceRevision') == p['sourceSha'] and identity.get('publication', {}).get('tag') == entry['tag'], 'Companion source/tag mismatch')
        require(positive(cap.get('newImages')) and bool(cap.get('pages')) and bool(cap.get('receipts')), 'Missing companion coverage')
        sha, size = cap.get('outputSha256'), cap.get('outputBytes')
    require(sha == entry['object'] and size == obj['bytes'], 'Capture archive SHA/size mismatch')


def extend(old, candidate):
    validate(old)
    keys(candidate, 'entry object')
    e, obj = candidate['entry'], candidate['object']
    require(e['publication'] is not None, 'New atlas must be published-release verified')
    hash_ = e['object']
    new = json.loads(json.dumps(old))
    if hash_ in new['objects']:
        require(new['objects'][hash_] == obj, 'Object locator cannot be changed')
    else:
        require(obj['storage']['kind'] == 'release-asset', 'New media must not create another Git/LFS blob')
        new['objects'][hash_] = obj
    ids = {x['id']: x for x in new['entries']}
    if e['id'] in ids:
        require(ids[e['id']] == e, 'History cannot be replaced')
        return new
    new['entries'].append(e)
    if e['kind'] == 'primary':
        channel = 'beta' if '-beta.' in e['tag'] else 'stable'
        current = new['channels'][channel]
        if current is None or version(e['tag']) > version(ids[current]['tag']):
            new['channels'][channel] = e['id']
    return validate(new)


def verify_history(old, updated):
    validate(old)
    validate(updated)
    require(updated['entries'][:len(old['entries'])] == old['entries'], 'Previous entries deleted, changed or reordered')
    require(all(updated['objects'].get(k) == v for k, v in old['objects'].items()), 'Previous object changed or deleted')


def commit_index(path, expected, updated):
    # O_EXCL serializes competing local writers; CAS also rejects stale plans.
    lock = path.with_suffix(path.suffix + '.lock')
    fd = os.open(lock, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
    temp = None
    try:
        require(digest(path.read_bytes()) == expected, 'Index changed since approval; retry against current index')
        verify_history(read_json(path), updated)
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as out:
            temp = Path(out.name)
            out.write((json.dumps(updated, ensure_ascii=False, indent=2) + '\n').encode())
            out.flush()
            os.fsync(out.fileno())
        os.chmod(temp, 0o644)
        os.replace(temp, path)
    finally:
        os.close(fd)
        if temp is not None and temp.exists():
            temp.unlink()
        lock.unlink()


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--index', type=Path, default=DEFAULT)
    commands = p.add_subparsers(dest='command', required=True)
    check = commands.add_parser('check')
    check.add_argument('--ref', default='HEAD')
    check.add_argument('--previous-index', type=Path, help='Owner-reviewed previous index for append-only comparison')
    add = commands.add_parser('append')
    add.add_argument('candidate', type=Path)
    add.add_argument('--expected-index-sha256', required=True)
    add.add_argument('--captures', type=Path, required=True)
    args = p.parse_args()
    old = read_json(args.index)
    if args.command == 'check':
        verify_git(old, args.ref)
        if args.previous_index:
            verify_history(read_json(args.previous_index), old)
        print(f'{len(old["entries"])} preserved atlases; {len(old["objects"])} unique objects; {old["channels"]}')
        return
    candidate = read_json(args.candidate)
    updated = extend(old, candidate)
    require(digest(args.index.read_bytes()) == args.expected_index_sha256, 'Stale index SHA')
    verify_git(old)
    hash_ = candidate['entry']['object']
    obj = updated['objects'][hash_]
    verify_capture_manifest(candidate['entry'], obj, args.captures)
    verify_public_release(candidate['entry'])
    require(obj['storage']['kind'] == 'release-asset', 'Legacy Git/LFS entries cannot be appended with new claims')
    verify_public_asset(hash_, obj)
    if updated != old:
        commit_index(args.index, args.expected_index_sha256, updated)
    print('Verified signed-out archive and published release; local index ready for owner review.')


if __name__ == '__main__':
    main()
