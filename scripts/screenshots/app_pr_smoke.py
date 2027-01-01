"""One read-only smoke of the exact owner PR integration commit, never a release."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess

from app_release import SHA, TAGS, api, recipe_digest, release_key


def identify_pr_smoke(*, repository, event, ref, event_sha, source, recipe,
                      actor, triggering_actor, version, parents, payload, get=api):
    owner, sep, _ = repository.partition('/')
    match = re.fullmatch(r'(.+)\+([1-9][0-9]*)', version)
    tag = 'v' + match[1] if match else ''
    channels = [name for name, pattern in TAGS.items() if pattern.fullmatch(tag)]
    number = payload.get('number')
    if (not sep or not owner or actor != owner or triggering_actor != owner
            or event != 'pull_request' or type(number) is not int or number <= 0
            or ref != f'refs/pull/{number}/merge'
            or not all(SHA.fullmatch(value) for value in (event_sha, source, recipe))
            or source != event_sha or recipe != source or len(channels) != 1
            or len(parents) != 2 or not all(SHA.fullmatch(p) for p in parents)
            or len(set((*parents, source))) != 3):
        raise ValueError('PR smoke requires the exact owner integration commit and app version')

    def check(pull, *, current=False):
        if not isinstance(pull, dict):
            raise ValueError('Missing PR identity')
        head, base, user = (pull.get(name) or {} for name in ('head', 'base', 'user'))
        if (pull.get('number') != number or pull.get('state') != 'open'
                or user.get('login') != owner
                or (head.get('repo') or {}).get('full_name') != repository
                or (base.get('repo') or {}).get('full_name') != repository
                or base.get('ref') != 'main' or not isinstance(head.get('ref'), str)
                or not head['ref'] or head['ref'] == 'main'
                or [base.get('sha'), head.get('sha')] != list(parents)
                or (current and pull.get('merge_commit_sha') != source)):
            raise ValueError('PR source, base, head, owner or current test merge changed')
        return head['ref']

    event_branch = check(payload.get('pull_request'))
    if check(get(f'pulls/{number}'), current=True) != event_branch:
        raise ValueError('PR head branch changed since the event')
    # The key intentionally has no published release ID/installer digests and
    # cannot match a published gallery or either full candidate QA mode.
    return {'captureMode': 'pr-smoke', 'candidatePR': number,
            'baseline': parents[0], 'reviewedHead': parents[1],
            'channel': channels[0], 'tag': tag, 'sha': source}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--recipe', required=True)
    p.add_argument('--ios-runner', choices=('macos-26-intel', 'macos-15'), required=True)
    args = p.parse_args()
    root = Path.cwd()
    head = subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip()
    if head != args.recipe or not SHA.fullmatch(head):
        raise ValueError('PR smoke recipe checkout changed')
    # The raw commit records its real parents even with a depth-one checkout.
    raw = subprocess.check_output(['git', 'cat-file', '-p', head], text=True)
    parents = re.findall(r'^parent ([0-9a-f]{40})$', raw.split('\n\n', 1)[0], re.M)
    spec = subprocess.check_output(['git', 'show', f'{head}:pubspec.yaml'], text=True)
    versions = re.findall(r'^version:\s*(\S+)\s*$', spec, re.M)
    if len(versions) != 1:
        raise ValueError('Missing or ambiguous candidate version')
    payload = json.loads(Path(os.environ['GITHUB_EVENT_PATH']).read_bytes())
    meta = identify_pr_smoke(repository=os.environ['GITHUB_REPOSITORY'],
        event=os.environ['GITHUB_EVENT_NAME'], ref=os.environ['GITHUB_REF'],
        event_sha=os.environ['GITHUB_SHA'], source=head, recipe=args.recipe,
        actor=os.environ['GITHUB_ACTOR'], triggering_actor=os.environ['GITHUB_TRIGGERING_ACTOR'],
        version=versions[0], parents=parents, payload=payload)
    digest = recipe_digest(root, head)
    key = release_key(meta, digest, args.ios_runner)
    outputs = {'tag': meta['tag'], 'sha': head, 'recipe': head,
               'digest': digest, 'runner': args.ios_runner, 'key': key,
               'candidate': 'true', 'quick': 'true'}
    print(json.dumps({**meta, **outputs}, ensure_ascii=False))
    with Path(os.environ['GITHUB_OUTPUT']).open('a') as out:
        for name, value in outputs.items():
            print(f'{name}={value}', file=out)


if __name__ == '__main__':
    main()
