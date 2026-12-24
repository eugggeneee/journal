"""Reconcile stable-only followups after an interrupted publication, never rewrite a release."""
import os
from pathlib import Path
from publish_verified import GitHub, PolicyError

STEPS = {'feed': 'Обновить источник AltStore после стабильного релиза',
         'gallery': 'Собрать галерею стабильного релиза'}


def pending(fetch, run, attempt, result):
    if result == 'published':
        return set(STEPS)
    if result == 'existing':
        return set()
    if result != 'recovered' or attempt < 1:
        raise PolicyError('Unknown publication outcome')
    # A worker may have died after GitHub published but before recording a step output.
    # Only the marker for this exact run makes this a recovery. Never adopt another run.
    done = set()
    for previous in range(attempt - 1, 0, -1):
        for page in range(1, 1001):
            batch = fetch('GET', f'/actions/runs/{run}/attempts/{previous}/jobs?per_page=100&page={page}')
            jobs = batch['jobs']
            for job in jobs:
                if job['name'] != 'Публикация релиза':
                    continue
                names = {s['name'] for s in job.get('steps', []) if s['conclusion'] == 'success'}
                done.update(k for k, v in STEPS.items() if v in names)
            if len(jobs) < 100:
                break
        else:
            raise PolicyError('Cannot prove stable followups: pagination limit')
        if done == STEPS.keys():
            break
    return set(STEPS) - done


if __name__ == '__main__':
    github = GitHub(os.environ['GITHUB_REPOSITORY'], os.environ['GH_TOKEN'])
    missing = pending(github.request, int(os.environ['GITHUB_RUN_ID']), int(os.environ['GITHUB_RUN_ATTEMPT']),
                      os.environ['PUBLICATION_RESULT'])
    with Path(os.environ['GITHUB_OUTPUT']).open('a') as out:
        for key in STEPS:
            print(f'{key}={str(key in missing).lower()}', file=out)
