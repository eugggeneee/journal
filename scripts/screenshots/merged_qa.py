"""Read-only admission for QA of one exact ordinary merge of an owner beta PR."""
import json
import os
from pathlib import Path
import re
import subprocess

from app_release import SHA, api


def demand(valid, error):
    if not valid:
        raise ValueError(error)


def identify(*, repository, event, ref, actor, triggering_actor, source, recipe, event_sha, workflow_sha, pr, get=api):
    owner = 'eugggeneee'
    demand(repository == owner + '/journal' and actor == triggering_actor == owner
           and event == 'workflow_dispatch' and ref == 'refs/heads/main'
           and bool(SHA.fullmatch(source)) and source == recipe == event_sha == workflow_sha
           and bool(re.fullmatch(r'[1-9][0-9]*', pr)), 'Expected owner dispatch on the exact main checkout')

    pull = get('pulls/' + pr)
    head, base = pull.get('head') or {}, pull.get('base') or {}
    h = head.get('sha') or ''
    demand(pull.get('number') == int(pr) and pull.get('state') == 'closed' and pull.get('merged') is True
           and pull.get('merged_at') and pull.get('merge_commit_sha') == source
           and (pull.get('user') or {}).get('login') == owner and (pull.get('merged_by') or {}).get('login') == owner
           and (head.get('repo') or {}).get('full_name') == (base.get('repo') or {}).get('full_name') == repository
           and base.get('ref') == 'main' and (head.get('ref') or '').startswith('beta/')
           and SHA.fullmatch(h) and h != source, 'Expected original merged owner beta PR')

    merge = get('git/commits/' + source)
    parents = [p.get('sha') for p in (merge.get('parents') or [])]
    demand(merge.get('sha') == source and len(parents) == 2 and parents[1] == h
           and bool(SHA.fullmatch(parents[0] or '')) and parents[0] not in (h, source),
           'Only an ordinary two-parent merge of the reviewed head is admissible')
    b = parents[0]
    hinfo = get('git/commits/' + h)
    tree = (merge.get('tree') or {}).get('sha') or ''
    demand(hinfo.get('sha') == h and bool(SHA.fullmatch(tree)) and tree == (hinfo.get('tree') or {}).get('sha'),
           'Merged tree is not the reviewed candidate tree')
    comparison = get('compare/' + b + '...' + h + '?per_page=1')
    demand(comparison.get('status') == 'ahead' and comparison.get('behind_by') == 0
           and (comparison.get('merge_base_commit') or {}).get('sha') == b,
           'Main base moved after the candidate was reviewed')
    main = get('git/ref/heads/main')
    demand(main.get('ref') == ref and (main.get('object') or {}).get('type') == 'commit'
           and main['object'].get('sha') == source, 'Main moved before admission')
    return {'source': source, 'recipe': recipe, 'baseline': b, 'reviewed_head': h, 'tree': tree, 'pr': int(pr)}


def main():
    env = os.environ
    recipe = subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip()
    out = identify(repository=env['GITHUB_REPOSITORY'], event=env['GITHUB_EVENT_NAME'],
                   ref=env['GITHUB_REF'], actor=env['GITHUB_ACTOR'], triggering_actor=env['GITHUB_TRIGGERING_ACTOR'],
                   source=env['REQUESTED_SHA'], recipe=recipe, event_sha=env['GITHUB_SHA'],
                   workflow_sha=env['GITHUB_WORKFLOW_SHA'], pr=env['MERGED_PR'])
    print(json.dumps(out, sort_keys=True))
    with Path(env['GITHUB_OUTPUT']).open('a') as stream:
        for key in ('source', 'recipe', 'baseline', 'reviewed_head', 'tree'):
            print(f'{key}={out[key]}', file=stream)


if __name__ == '__main__':
    main()
