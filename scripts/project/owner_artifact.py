"""Authenticate a successful Actions artifact ZIP for an explicit local owner handoff."""
from __future__ import annotations

import hashlib
from datetime import datetime
import json
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import subprocess
import zipfile

SHA = re.compile(r'[0-9a-f]{40}\Z')
DIGEST = re.compile(r'sha256:[0-9a-f]{64}\Z')
MAX_BYTES = 8 * 1024**3
MAX_FILES = 100000


def require(ok, message):
    if not ok:
        raise ValueError(message)


def sha256(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def run_receipt(get, repository, run, workflow, artifact, upload_job, upload_step):
    require(type(run) is int and run > 0, 'Invalid owner handoff run ID')
    event = get(f'actions/runs/{run}')
    require(event.get('id') == run and event.get('path') == workflow
            and event.get('status') == 'completed' and event.get('conclusion') == 'success'
            and event.get('repository', {}).get('full_name') == repository
            and event.get('head_repository', {}).get('full_name') == repository
            and event.get('repository', {}).get('id') == event.get('head_repository', {}).get('id')
            and SHA.fullmatch(event.get('head_sha', '')), 'Untrusted, incomplete or foreign handoff run')
    listing = get(f'actions/runs/{run}/artifacts?per_page=100')
    require(listing.get('total_count') == len(listing.get('artifacts', [])), 'Incomplete handoff artifact listing')
    matches = [a for a in listing['artifacts'] if a.get('name') == artifact]
    require(len(matches) == 1, 'Missing or ambiguous owner handoff artifact')
    a = matches[0]
    require(type(a.get('id')) is int and a['id'] > 0, 'Invalid artifact ID')
    actual = get(f'actions/artifacts/{a["id"]}')
    wr = actual.get('workflow_run', {})
    require(all(actual.get(k) == a.get(k) for k in ('id', 'name', 'digest', 'size_in_bytes', 'expired', 'created_at'))
            and actual.get('expired') is False and type(actual.get('size_in_bytes')) is int
            and 0 < actual['size_in_bytes'] <= MAX_BYTES and DIGEST.fullmatch(actual.get('digest') or '')
            and wr.get('id') == run and wr.get('head_sha') == event['head_sha']
            and wr.get('repository_id') == wr.get('head_repository_id') == event['repository']['id'],
            'Artifact does not belong to the successful handoff run')
    jobs = get(f'actions/runs/{run}/jobs?filter=latest&per_page=100')
    require(jobs.get('total_count') == len(jobs.get('jobs', [])), 'Incomplete handoff job listing')
    matches = [j for j in jobs['jobs'] if j.get('name') == upload_job]
    require(len(matches) == 1 and matches[0].get('status') == 'completed'
            and matches[0].get('conclusion') == 'success', 'Missing successful owner handoff job')
    job = matches[0]
    steps = [s for s in job.get('steps', []) if s.get('name') == upload_step]
    require(len(steps) == 1 and steps[0].get('conclusion') == 'success', 'Missing successful owner handoff upload')
    step = steps[0]
    def stamp(value):
        require(isinstance(value, str), 'Missing upload time provenance')
        return datetime.fromisoformat(value.replace('Z', '+00:00'))
    require(stamp(job.get('started_at')) <= stamp(step.get('started_at')) <= stamp(actual.get('created_at'))
            <= stamp(step.get('completed_at')) <= stamp(job.get('completed_at')),
            'Artifact was not uploaded by the successful latest handoff step')
    return event, actual


def extract(path, receipt, output, roots, root_files=()):
    """Strict streamed ZIP checksum and CRC readback; reject links and traversal."""
    path, output = Path(path), Path(output)
    require(path.is_file() and not path.is_symlink() and path.stat().st_size == receipt['size_in_bytes']
            and f'sha256:{sha256(path)}' == receipt['digest'], 'Owner handoff ZIP digest or size mismatch')
    require(not output.exists() and not output.is_symlink(), 'Owner handoff output must be new')
    with zipfile.ZipFile(path) as archive:
        members = archive.infolist()
        require(0 < len(members) <= MAX_FILES and sum(x.file_size for x in members) <= MAX_BYTES,
                'Unsafe owner handoff ZIP footprint')
        seen = set()
        for entry in members:
            name = entry.filename
            clean = name.rstrip('/')
            rel = PurePosixPath(clean)
            mode = stat.S_IFMT(entry.external_attr >> 16)
            require(entry.orig_filename == name and '\\' not in name and not rel.is_absolute()
                    and clean == rel.as_posix() and rel.parts
                    and all(p not in ('', '.', '..') for p in clean.split('/'))
                    and (rel.parts[0] in roots and (entry.is_dir() or len(rel.parts) > 1)
                         or len(rel.parts) == 1 and rel.parts[0] in root_files and not entry.is_dir())
                    and mode in (0, stat.S_IFDIR if entry.is_dir() else stat.S_IFREG)
                    and not entry.flag_bits & 1 and rel not in seen,
                    f'Unsafe or duplicate owner handoff member: {name!r}')
            seen.add(rel)
        output.mkdir()
        for entry in members:
            target = output.joinpath(*PurePosixPath(entry.filename).parts)
            if entry.is_dir():
                target.mkdir(parents=True, exist_ok=True)
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                with archive.open(entry) as source, target.open('xb') as dest:
                    shutil.copyfileobj(source, dest)
        require(all((output / root).is_dir() for root in roots)
                and all((output / name).is_file() for name in root_files), 'Incomplete owner handoff ZIP')


def owner_account(repository):
    """Do not manufacture Git identity; require the authenticated repository owner."""
    user = json.loads(subprocess.check_output(['gh', 'api', 'user']))
    login, numeric = user.get('login'), user.get('id')
    require(isinstance(login, str) and login.casefold() == repository.split('/')[0].casefold()
            and type(numeric) is int and numeric > 0 and user.get('type') == 'User',
            'Only the authenticated repository owner can publish this handoff')
    emails = {f'{numeric}+{login}@users.noreply.github.com'.casefold(),
              f'{login}@users.noreply.github.com'.casefold()}
    response = subprocess.run(['gh', 'api', 'user/emails'], capture_output=True, text=True)
    if response.returncode == 0:
        emails.update(x['email'].casefold() for x in json.loads(response.stdout)
                      if x.get('verified') is True and isinstance(x.get('email'), str))
    return emails


def check_owner_commit(repo, emails):
    content = subprocess.check_output(['git', 'show', '-s', '--format=%ae%n%ce%n%B', 'HEAD'], cwd=repo, text=True)
    author, committer, message = content.split('\n', 2)
    require(author.casefold() in emails and committer.casefold() in emails
            and not re.search(r'(?im)^Co-authored-by\s*:', message),
            'Commit author and committer must be authentic owner identities; no co-author trailers')
