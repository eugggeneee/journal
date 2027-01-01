"""Find complete native/CI receipts for the exact release commit. Missing proof is rebuilt."""
from __future__ import annotations

import os
import re
from pathlib import Path
import sys
from urllib.parse import urlencode

from publish_verified import GitHub, PolicyError, SHA

NATIVE = 'native-app.yml'
CI = 'ci.yml'
EXPECTED_JOBS = {
    NATIVE: {'apple (iPhone)', 'apple (iPad)', 'android (pixel_6)', 'android (pixel_tablet)'},
    CI: {'Проверка репозитория', 'Анализ и тесты (0)', 'Анализ и тесты (1)'},
}


# Require the actual device operation and its successful receipt upload.
APPLE_STEPS = {'Verify native tracking boundaries','Build native Apple hosts',
               'Verify installed Apple host lifecycle','Preserve verified native receipt'}
ANDROID_STEPS = {'Build native Android hosts','Verify installed Android host lifecycle',
                 'Preserve verified native receipt'}
CI_STEPS = {
    'Проверка репозитория': {'Run python3 scripts/project/check.py',
                             'Run python3 -m unittest discover -s test/project -p "*_test.py"'},
    'Анализ и тесты (0)': {'Run flutter analyze', 'Выполнить группу тестов'},
    'Анализ и тесты (1)': {'Выполнить группу тестов'},
}


def successful_steps(job, workflow):
    done = {s['name'] for s in job.get('steps', []) if s['conclusion'] == 'success'}
    name = job['name']
    if workflow == CI:
        need = CI_STEPS.get(name)
        return need is None or need <= done
    if name.startswith('apple ('):
        return APPLE_STEPS <= done
    if name.startswith('android ('):
        return ANDROID_STEPS <= done
    return True


def native_artifacts(data, rid, sha, repository_id, attempt):
    """Return one full artifact per device, bound to this run's exact SHA.

    GitHub retains artifacts with the same name across attempts. Never choose
    an older artifact merely because the latest one is expired or incomplete.
    """
    artifacts = data['artifacts']
    if len(artifacts) != data['total_count']:
        return []
    chosen = []
    for device in ('iPhone','iPad','pixel_6','pixel_tablet'):
        prefix = f'native-app-{device}-{rid}-'
        matches = [(int(tail), a) for a in artifacts if a['name'].startswith(prefix)
                   and (tail := a['name'][len(prefix):]).isascii() and tail.isdigit()
                   and 1 <= int(tail) <= attempt and str(int(tail)) == tail]
        if not matches:
            return []
        latest = max(n for n, _ in matches)
        candidates = [a for n, a in matches if n == latest]
        if len(candidates) != 1:
            return []
        a = candidates[0]
        src = a.get('workflow_run') or {}
        digest = a.get('digest') or ''
        if (not isinstance(a.get('id'), int) or a['id'] <= 0 or a['expired'] or a['size_in_bytes'] <= 0 or len(digest) != 71 or
                not digest.startswith('sha256:') or re.fullmatch(r'[0-9a-f]{64}', digest[7:]) is None or
                src.get('id') != rid or src.get('head_sha') != sha or
                src.get('repository_id') != repository_id or src.get('head_repository_id') != repository_id):
            return []
        chosen.append(a)
    return chosen


def receipt(api, repo, workflow, sha):
    query = urlencode({'head_sha': sha, 'status': 'success', 'per_page': 30})
    runs = api('GET', f'/actions/workflows/{workflow}/runs?{query}')['workflow_runs']
    for run in runs:
        if (run['head_sha'] != sha or run['path'] != '.github/workflows/' + workflow or
                run['status'] != 'completed' or run['conclusion'] != 'success' or
                run['repository']['full_name'].lower() != repo.lower() or
                run['head_repository'] is None or run['head_repository']['full_name'].lower() != repo.lower()):
            continue
        if workflow == CI and (run['event'] not in ('push', 'workflow_dispatch') or run['head_branch'] != 'main'):
            continue
        # A PR may run untrusted code or test a synthetic merge; never accept it as release proof.
        if workflow == NATIVE and (run['event'] != 'workflow_dispatch' or run['head_branch'] != 'main' or
                run.get('actor', {}).get('login') != repo.split('/')[0] or
                run.get('triggering_actor', {}).get('login') != repo.split('/')[0]):
            continue
        rid, attempt = int(run['id']), int(run['run_attempt'])
        # Latest result per job across attempts includes already-green jobs from a failed-jobs rerun.
        jobs = api('GET', f'/actions/runs/{rid}/jobs?filter=latest&per_page=100')
        names = {j['name'] for j in jobs['jobs']}
        if (len(jobs['jobs']) != jobs['total_count'] or
                len(names) != len(jobs['jobs']) or not EXPECTED_JOBS[workflow].issubset(names) or
                any(j['conclusion'] != 'success' or not successful_steps(j, workflow) for j in jobs['jobs'])):
            continue
        if workflow == NATIVE:
            data = api('GET', f'/actions/runs/{rid}/artifacts?per_page=100')
            artifacts = native_artifacts(data, rid, sha, run['repository']['id'], attempt)
            if not artifacts:
                continue
            for a in artifacts:
                print(f"Native proof: {a['name']} id={a['id']} {a['digest']}")
        return f'{rid}/{attempt}'
    return ''


def main():
    sha = os.environ['RELEASE_SHA']
    if not SHA.fullmatch(sha):
        sys.exit('Invalid release commit')
    repo = os.environ['GITHUB_REPOSITORY']
    github = GitHub(repo, os.environ['GH_TOKEN'])
    results = {}
    for key, workflow in [('ci', CI), ('native', NATIVE)]:
        run = receipt(github.request, repo, workflow, sha)
        results[key] = 'true' if run else 'false'
        print(f'{key}: ' + (f'https://github.com/{repo}/actions/runs/{run.split("/")[0]} (attempt {run.split("/")[1]}, {sha})' if run else 'run fresh checks'))
    with Path(os.environ['GITHUB_OUTPUT']).open('a') as stream:
        for key, value in results.items():
            print(f'{key}={value}', file=stream)


if __name__ == '__main__':
    try:
        main()
    except (OSError, KeyError, PolicyError) as exc:
        sys.exit(str(exc))
