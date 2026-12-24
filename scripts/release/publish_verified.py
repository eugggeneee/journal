"""Publish exactly two already tested installers. No replacement/deletion API exists here."""
from __future__ import annotations

import argparse
import hashlib
import http.client
import json
import os
import re
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import quote, urlencode

TAG = re.compile(r'v\d+\.\d+\.\d+(?:\.a\d+)?(?:-(?:beta|rc)\.\d+)?')
SHA = re.compile(r'[0-9a-f]{40}')
REPO = re.compile(r'[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+')


class PolicyError(ValueError):
    """Stop the operation without printing tokens or arbitrary remote responses."""


@dataclass(frozen=True)
class Installer:
    path: Path
    size: int
    digest: str


def inventory(tag, directory):
    if not TAG.fullmatch(tag):
        raise PolicyError('Invalid release tag')
    result = {}
    for suffix in ('android.apk', 'ios.ipa'):
        path = directory / f'Journal-{tag}-{suffix}'
        if not path.is_file() or path.is_symlink() or path.stat().st_size <= 0:
            raise PolicyError(f'Missing installer: {path.name}')
        with path.open('rb') as stream:
            digest = hashlib.file_digest(stream, 'sha256').hexdigest()
        result[path.name] = Installer(path, path.stat().st_size, 'sha256:' + digest)
    return result


class GitHub:
    """Fixed GitHub.com endpoints; never forward credentials to redirects/external URLs."""
    def __init__(self, repo, token):
        if not REPO.fullmatch(repo) or not token:
            raise PolicyError('Repository or GitHub token is missing')
        self.repo = repo
        self.token = token

    def request(self, method, path, *, value=None, upload=None, missing_ok=False):
        if not path.startswith('/') or (value is not None and upload is not None):
            raise PolicyError('Invalid request')
        host = 'uploads.github.com' if upload else 'api.github.com'
        headers = {'Authorization': 'Bearer ' + self.token, 'User-Agent': 'Journal-release',
                   'X-GitHub-Api-Version': '2022-11-28', 'Accept': 'application/vnd.github+json'}
        # Only reads are retried; a timed-out write may already have succeeded.
        attempts = 3 if method == 'GET' else 1
        for attempt in range(attempts):
            conn = http.client.HTTPSConnection(host, timeout=120)
            stream = None
            try:
                payload = None
                if value is not None:
                    payload = json.dumps(value, ensure_ascii=False).encode()
                    headers['Content-Type'] = 'application/json'
                elif upload:
                    stream = upload.path.open('rb')
                    payload = stream
                    headers.update({'Content-Type': 'application/octet-stream',
                                    'Content-Length': str(upload.size)})
                conn.request(method, '/repos/' + self.repo + path, payload, headers)
                reply = conn.getresponse()
                status = reply.status
                data = reply.read()
                if status == 404 and missing_ok and method == 'GET':
                    return None
                if status in (429, 502, 503, 504) and attempt + 1 < attempts:
                    delay = reply.getheader('Retry-After', '1')
                    if not delay.isdigit() or int(delay) > 10:
                        raise PolicyError(f'GitHub {method} {path}: HTTP {status}; retry later')
                    time.sleep(int(delay))
                    continue
                if not 200 <= status < 300:
                    raise PolicyError(f'GitHub {method} {path}: HTTP {status}')
                return json.loads(data) if data else None
            finally:
                if stream:
                    stream.close()
                conn.close()
        raise PolicyError('Retry budget exhausted')

    def tag(self, name):
        obj = self.request('GET', '/git/ref/tags/' + quote(name, safe=''), missing_ok=True)
        if obj is None:
            return None
        obj = obj['object']
        for _ in range(10):
            if obj.get('type') == 'commit' and SHA.fullmatch(obj['sha']):
                return obj['sha']
            if obj.get('type') != 'tag' or not SHA.fullmatch(obj['sha']):
                break
            obj = self.request('GET', '/git/tags/' + obj['sha'])['object']
        raise PolicyError('Tag does not resolve to one commit')

    def get(self, tag):
        public = self.request('GET', '/releases/tags/' + quote(tag, safe=''), missing_ok=True)
        if public is not None:
            return public
        # Authenticated owners can list drafts. A fresh run never takes over a foreign draft.
        for page in range(1, 1001):
            values = self.request('GET', f'/releases?per_page=100&page={page}')
            matches = [r for r in values if r['tag_name'] == tag]
            if len(matches) > 1:
                raise PolicyError('Ambiguous releases with the same tag')
            if matches:
                return matches[0]
            if len(values) < 100:
                return None
        raise PolicyError('Release pagination limit')

    def draft(self, tag, sha, notes):
        return self.request('POST', '/releases', value={
            'tag_name': tag, 'target_commitish': sha, 'name': 'Journal ' + tag,
            'body': notes, 'draft': True, 'prerelease': '-' in tag})

    def upload(self, release_id, asset):
        self.request('POST', f'/releases/{int(release_id)}/assets?' +
                     urlencode({'name': asset.path.name}), upload=asset)

    def state(self, release_id):
        return self.request('GET', f'/releases/{int(release_id)}')

    def create_ref(self, tag, sha):
        # Create-only: GitHub rejects an existing ref; never update or force a tag.
        self.request('POST', '/git/refs', value={'ref': 'refs/tags/' + tag, 'sha': sha})

    def publish(self, release_id, prerelease):
        return self.request('PATCH', f'/releases/{int(release_id)}', value={
            'draft': False, 'prerelease': prerelease, 'make_latest': 'false' if prerelease else 'true'})


def validate(release, tag, files, *, partial=False):
    if release['tag_name'] != tag or release['prerelease'] is not ('-' in tag):
        raise PolicyError('Tag or prerelease flag differs')
    seen = set()
    for item in release['assets']:
        name = item['name']
        if name in seen or name not in files:
            raise PolicyError(f'Unexpected asset: {name}')
        seen.add(name)
        expected = files[name]
        if (item['state'], item['size'], item.get('digest')) != (
                'uploaded', expected.size, expected.digest):
            raise PolicyError(f'Remote bytes differ or incomplete: {name}')
    if not partial and files.keys() != seen:
        raise PolicyError('Release must contain exactly the APK and IPA')
    return seen


def execute(remote, tag, sha, create_tag, run_id, files, notes):
    if not SHA.fullmatch(sha) or not re.fullmatch(r'[1-9]\d*', run_id):
        raise PolicyError('Invalid source SHA or run ID')
    # Mark only drafts written by this run; a new binary or another release cannot resume them.
    manifest = ';'.join(k + ':' + v.digest for k, v in sorted(files.items()))
    marker = f'<!-- journal-publish:v1 run={run_id} sha={sha} {manifest} -->'
    release = remote.get(tag)
    ref = remote.tag(tag)
    if ref not in (None, sha) or (not create_tag and ref != sha):
        raise PolicyError('Remote tag is absent or points to another commit')
    if release is not None and not release['draft']:
        if ref != sha:
            raise PolicyError('Public release must resolve to the requested commit')
        validate(release, tag, files)
        return 'recovered' if marker in release.get('body', '').splitlines() else 'existing'
    if release is None:
        if create_tag and ref is not None:
            raise PolicyError('Another publisher created the tag')
        release = remote.draft(tag, sha, notes.rstrip() + '\n\n' + marker)
    if (release.get('draft') is not True or release.get('target_commitish') != sha or
            marker not in release.get('body', '').splitlines()):
        raise PolicyError('Draft not owned by these exact run inputs')
    seen = validate(release, tag, files, partial=True)
    release_id = release['id']
    for name in sorted(files.keys() - seen):
        remote.upload(release_id, files[name])
    # Never promote a partial draft. Re-read from GitHub rather than trusting upload success.
    draft = remote.state(release_id)
    if draft.get('draft') is not True or draft.get('target_commitish') != sha or marker not in draft.get('body', '').splitlines():
        raise PolicyError('Draft changed during upload')
    validate(draft, tag, files)
    ref = remote.tag(tag)
    if create_tag and ref is None:
        remote.create_ref(tag, sha)
    if remote.tag(tag) != sha:
        raise PolicyError('Tag changed before publication')
    remote.publish(release_id, '-' in tag)
    final = remote.state(release_id)
    if final.get('draft') is not False or remote.tag(tag) != sha:
        raise PolicyError('Could not confirm the published release at its commit')
    validate(final, tag, files)
    return 'published'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--plan', action='store_true', help='Local installer manifest only. No HTTP or credentials.')
    parser.add_argument('--directory', type=Path, default=Path('dist'))
    args = parser.parse_args()
    tag = os.environ['TAG']
    files = inventory(tag, args.directory)
    if args.plan:
        print(json.dumps({k: {'size': v.size, 'digest': v.digest} for k, v in files.items()}, indent=2))
        return
    remote = GitHub(os.environ['GITHUB_REPOSITORY'], os.environ['GH_TOKEN'])
    outcome = execute(remote, tag, os.environ['RELEASE_SHA'], os.environ['CREATE_TAG'] == 'true',
                      os.environ['GITHUB_RUN_ID'], files, Path('notes.md').read_text(encoding='utf-8'))
    with open(os.environ['GITHUB_OUTPUT'], 'a', encoding='utf-8') as out:
        print('result=' + outcome, file=out)
    print(outcome)


if __name__ == '__main__':
    try:
        main()
    except (OSError, KeyError, ValueError, http.client.HTTPException) as exc:
        sys.exit(str(exc))
