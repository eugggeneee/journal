"""Owner quick PR smoke is exact integration source, never published evidence."""
from copy import deepcopy
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/screenshots'))
from app_pr_smoke import identify_pr_smoke
from app_release import INPUTS, release_key

REPO = 'owner/journal'
OWNER = 'owner'
BASE, HEAD, MERGE = 'a'*40, 'b'*40, 'c'*40
TAG = 'v1.1.1-beta.29'
NUMBER = 184


def pull(base=BASE, head=HEAD, merge=MERGE):
    return {'number': NUMBER, 'state': 'open', 'user': {'login': OWNER},
            'merge_commit_sha': merge,
            'head': {'sha': head, 'ref': 'refactor/native-tracking-only', 'repo': {'full_name': REPO}},
            'base': {'sha': base, 'ref': 'main', 'repo': {'full_name': REPO}}}


def inputs():
    return dict(repository=REPO, event='pull_request', ref=f'refs/pull/{NUMBER}/merge',
                event_sha=MERGE, source=MERGE, recipe=MERGE, actor=OWNER,
                triggering_actor=OWNER, version='1.1.1-beta.29+105', parents=[BASE, HEAD],
                payload={'number': NUMBER, 'pull_request': pull()})


def git(root, *args):
    return subprocess.check_output(['git', *args], cwd=root, text=True, stderr=subprocess.PIPE).strip()


class PRSmoke(unittest.TestCase):
    def test_exact_merge_distinct_from_published_or_full_candidate(self):
        calls = []
        def get(route):
            calls.append(route); return pull()
        meta = identify_pr_smoke(**inputs(), get=get)
        self.assertEqual(calls, ['pulls/184'])
        self.assertEqual(meta, {'captureMode':'pr-smoke', 'candidatePR':NUMBER,
            'baseline':BASE, 'reviewedHead':HEAD, 'channel':'beta', 'tag':TAG, 'sha':MERGE})
        key = release_key(meta, 'd'*64, 'macos-15')
        full = {**meta, 'captureMode':'candidate-qa'}
        published = {'channel':'beta','tag':TAG,'sha':MERGE,'release_id':123,'assets':{}}
        self.assertNotEqual(key, release_key(full, 'd'*64, 'macos-15'))
        self.assertNotEqual(key, release_key(published, 'd'*64, 'macos-15'))
        stable = identify_pr_smoke(**(inputs() | {'version':'1.2.0+106'}), get=get)
        self.assertEqual((stable['tag'],stable['channel']), ('v1.2.0','stable'))

    def test_wrong_actor_event_recipe_ref_version_or_parents_rejected_before_api(self):
        cases = ({'actor':'intruder'}, {'triggering_actor':'intruder'},
                 {'event':'workflow_dispatch'}, {'ref':'refs/heads/main'},
                 {'source':HEAD}, {'recipe':HEAD}, {'event_sha':HEAD},
                 {'version':'1.1.1-beta.29'}, {'parents':[HEAD, BASE]},
                 {'parents':[BASE]}, {'parents':[BASE, HEAD, 'd'*40]},
                 {'parents':[MERGE, HEAD]}, {'payload':{'number':NUMBER+1,'pull_request':pull()}})
        for change in cases:
            with self.subTest(change=change), self.assertRaises(ValueError):
                identify_pr_smoke(**(inputs() | change), get=lambda _: self.fail('unexpected API'))

    def test_changed_pr_owner_repository_branch_merge_or_two_parents_refused(self):
        cases = ((('user','login'),'other'), (('state',),'closed'), (('number',),NUMBER+1),
                 (('head','repo','full_name'),'fork/journal'), (('base','repo','full_name'),'other/journal'),
                 (('head','sha'),'d'*40), (('base','sha'),'d'*40), (('head','ref'),'other'),
                 (('base','ref'),'other'), (('merge_commit_sha',),'d'*40))
        for path, value in cases:
            data = deepcopy(pull()); cursor = data
            for key in path[:-1]: cursor = cursor[key]
            cursor[path[-1]] = value
            with self.subTest(path=path), self.assertRaises(ValueError):
                identify_pr_smoke(**inputs(), get=lambda _: data)
            if path not in (("merge_commit_sha",), ("head", "ref")):
                with self.subTest(event_path=path), self.assertRaises(ValueError):
                    identify_pr_smoke(**(inputs() | {'payload':{'number':NUMBER,'pull_request':data}}),
                                      get=lambda _: self.fail('unexpected API'))

    def test_actual_cli_uses_raw_parents_of_shallow_merge_and_one_pr_api(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder); repo = root/'source'; repo.mkdir()
            git(repo,'init','-q','-b','main')
            for path in INPUTS:
                name=path+'/fixture' if path.startswith('scripts/') else path
                file=repo/name; file.parent.mkdir(parents=True,exist_ok=True)
                file.write_text('version: 1.1.1-beta.29+105\n' if name=='pubspec.yaml' else name)
            def commit(label):
                git(repo,'add','.'); git(repo,'-c','user.name=test','-c','user.email=test@example.com','commit','-qm',label)
                return git(repo,'rev-parse','HEAD')
            base = commit('base')
            git(repo,'switch','-qc','feature'); (repo/'feature.txt').write_text('candidate')
            head = commit('candidate'); git(repo,'switch','-q','main')
            git(repo,'-c','user.name=test','-c','user.email=test@example.com','merge','--no-ff','-qm','merge','feature')
            merge = git(repo,'rev-parse','HEAD')
            shallow=root/'clone'; git(root,'clone','-q','--depth=1',repo.as_uri(),str(shallow))
            self.assertEqual(git(shallow,'rev-parse','--is-shallow-repository'),'true')
            git(shallow,'checkout','--detach','-q',merge)
            data = pull(base,head,merge); payload = root/'event.json'; payload.write_text(json.dumps({'number':NUMBER,'pull_request':data}))
            output=root/'output'; mock_bin=root/'bin'; mock_bin.mkdir()
            gh=mock_bin/'gh'; gh.write_text('#!/usr/bin/env python3\nimport os,sys,json\nassert sys.argv[1:]==["api","repos/owner/journal/pulls/184"]\nprint(os.environ["TEST_PR_JSON"])\n'); gh.chmod(0o755)
            env={**os.environ,'PATH':str(mock_bin)+os.pathsep+os.environ['PATH'],'GITHUB_REPOSITORY':REPO,
                 'GITHUB_EVENT_NAME':'pull_request','GITHUB_REF':f'refs/pull/{NUMBER}/merge',
                 'GITHUB_SHA':merge,'GITHUB_ACTOR':OWNER,'GITHUB_TRIGGERING_ACTOR':OWNER,
                 'GITHUB_EVENT_PATH':str(payload),'GITHUB_OUTPUT':str(output),'TEST_PR_JSON':json.dumps(data)}
            raw=subprocess.check_output([sys.executable,str(ROOT/'scripts/screenshots/app_pr_smoke.py'),
                                         '--recipe',merge,'--ios-runner','macos-15'],cwd=shallow,env=env,text=True)
            result=json.loads(raw); self.assertEqual((result['baseline'],result['reviewedHead']),(base,head))
            self.assertEqual((result['sha'],result['recipe'],result['tag'],result['captureMode']),(merge,merge,TAG,'pr-smoke'))
            values=dict(line.split('=',1) for line in output.read_text().splitlines())
            self.assertEqual((values['candidate'],values['quick']),('true','true'))
            self.assertNotIn('assets',result); self.assertNotIn('release_id',result)

    def test_workflow_smoke_never_promotes_or_publishes(self):
        workflow=(ROOT/'.github/workflows/screenshots.yml').read_text()
        import re
        parts=re.split(r'^  ([a-z_]+):\n',workflow.split('\njobs:\n',1)[1],flags=re.M)
        jobs=dict(zip(parts[1::2],parts[2::2]))
        self.assertIn('github.actor == github.repository_owner',jobs['plan'])
        self.assertIn('github.triggering_actor == github.repository_owner',jobs['plan'])
        self.assertIn('scripts/screenshots/app_pr_smoke.py',jobs['plan'])
        self.assertIn('[[ "$GITHUB_EVENT_NAME" == pull_request ]]',jobs['plan'])
        self.assertIn('[[ "$GITHUB_EVENT_NAME" == workflow_dispatch ]]',jobs['plan'])
        for name in ('publish','penpot_current'):
            guard=next(line for line in jobs[name].splitlines() if line.startswith('    if:'))
            self.assertIn("needs.plan.outputs.smoke != 'true'",guard)
            self.assertIn("needs.plan.outputs.candidate == 'false'",guard)
        for name in ('assemble','android_gallery'):
            self.assertIn("needs.plan.outputs.smoke != 'true' && needs.plan.outputs.candidate == 'false'",jobs[name])


if __name__ == '__main__':
    unittest.main()
