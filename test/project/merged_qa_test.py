"""Owner merge admission: immutable main, original PR topology and no publication."""
from copy import deepcopy
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/screenshots'))
from merged_qa import identify
from app_candidate import identify_candidate
from app_release import release_key


M, H, B, TREE = (s * 40 for s in 'abcd')
OWNER, PR, TAG = 'eugggeneee', '17', 'v1.1.1-beta.28'
REPO = OWNER + '/journal'
REF = 'refs/heads/main'
ENV = dict(repository=REPO, event='workflow_dispatch', ref=REF, actor=OWNER,
           triggering_actor=OWNER, source=M, recipe=M, event_sha=M, workflow_sha=M, pr=PR)
COMMIT = 'git/commits/'
COMPARE = f'compare/{B}...{H}?per_page=1'
PULL = 'pulls/' + PR
MAIN = 'git/ref/heads/main'


def fixtures():
    return {PULL: {'number': int(PR), 'state': 'closed', 'merged': True,
                   'merged_at': '2026-12-31T12:00:00Z', 'merge_commit_sha': M,
                   'head': {'ref': 'beta/test', 'sha': H, 'repo': {'full_name': REPO}},
                   'base': {'ref': 'main', 'repo': {'full_name': REPO}},
                   'user': {'login': OWNER}, 'merged_by': {'login': OWNER}},
            COMMIT+M: {'sha': M, 'parents': [{'sha': B}, {'sha': H}], 'tree': {'sha': TREE}},
            COMMIT+H: {'sha': H, 'tree': {'sha': TREE}},
            COMPARE: {'status': 'ahead', 'behind_by': 0, 'merge_base_commit': {'sha': B}},
            MAIN: {'ref': REF, 'object': {'type': 'commit', 'sha': M}}}


class MergedQA(unittest.TestCase):
    def test_exact_merge_and_original_main_parent(self):
        seen = []
        def read(route):
            seen.append(route)
            return fixtures()[route]
        result = identify(**ENV, get=read)
        self.assertEqual(result, dict(source=M, recipe=M, baseline=B, reviewed_head=H, tree=TREE, pr=int(PR)))
        self.assertEqual(seen, [PULL, COMMIT+M, COMMIT+H, COMPARE, MAIN])

    def test_command_emits_only_validated_immutable_shas_and_no_partial_output(self):
        import contextlib
        import io
        import json
        import tempfile
        from unittest.mock import patch
        import merged_qa
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)/'out'
            env = dict(GITHUB_REPOSITORY=REPO, GITHUB_EVENT_NAME='workflow_dispatch', GITHUB_REF=REF,
                       GITHUB_ACTOR=OWNER, GITHUB_TRIGGERING_ACTOR=OWNER, REQUESTED_SHA=M,
                       GITHUB_SHA=M, GITHUB_WORKFLOW_SHA=M, MERGED_PR=PR, GITHUB_OUTPUT=str(out))
            data = fixtures()
            def call(args, **kw):
                if args == ['git','rev-parse','HEAD']:
                    return M+'\n'
                self.assertEqual(args[:2], ['gh','api'])
                prefix = 'repos/'+REPO+'/'
                self.assertTrue(args[2].startswith(prefix))
                return json.dumps(data[args[2][len(prefix):]]).encode()
            with patch.dict(merged_qa.os.environ, env, clear=True), patch.object(
                    merged_qa.subprocess, 'check_output', call), contextlib.redirect_stdout(io.StringIO()):
                data[MAIN]['object']['sha'] = B
                with self.assertRaises(ValueError):
                    merged_qa.main()
                self.assertFalse(out.exists())
                data[MAIN]['object']['sha'] = M
                merged_qa.main()
            self.assertEqual(dict(x.split('=',1) for x in out.read_text().splitlines()),
                             dict(source=M, recipe=M, baseline=B, reviewed_head=H, tree=TREE))

    def test_wrong_actor_ref_source_and_untrusted_inputs_fail_before_lookup(self):
        for field, value in [('event', 'pull_request'), ('ref', 'refs/tags/'+TAG),
                ('ref', 'refs/heads/beta/test'), ('actor', 'other'), ('triggering_actor', 'other'),
                ('repository', 'fork/journal'), ('pr', '17/commits'), ('pr', '0'),
                ('event_sha', H), ('workflow_sha', H), ('recipe', H), ('source', H), ('source', M[:7])]:
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                identify(**(ENV | {field:value}), get=lambda _: self.fail('unexpected API'))

    def test_mismatch_ref_owner_parent_tree_base_or_same_pr_number_cannot_be_substituted(self):
        for path, value in [
            ((PULL, 'number'), 11), ((PULL, 'merged'), False), ((PULL, 'merged_at'), None),
            ((PULL, 'state'), 'open'), ((PULL, 'merge_commit_sha'), B),
            ((PULL, 'user', 'login'), 'other'), ((PULL, 'merged_by', 'login'), 'other'),
            ((PULL, 'head', 'ref'), 'unrelated'), ((PULL, 'head', 'sha'), B),
            ((PULL, 'head', 'repo', 'full_name'), 'fork/journal'), ((PULL, 'base', 'repo', 'full_name'), 'fork/journal'),
            ((PULL, 'base', 'ref'), 'develop'), ((COMMIT+M, 'sha'), H),
            ((COMMIT+M, 'parents'), [{'sha': B}]), ((COMMIT+M, 'parents'), [{'sha': H}, {'sha': B}]),
            ((COMMIT+M, 'parents'), [{'sha': B}, {'sha': H}, {'sha': TREE}]),
            ((COMMIT+H, 'tree', 'sha'), B), ((COMMIT+H, 'sha'), M), ((COMMIT+M, 'tree', 'sha'), ''),
            ((COMPARE, 'status'), 'diverged'), ((COMPARE, 'behind_by'), 1),
            ((COMPARE, 'merge_base_commit', 'sha'), TREE), ((MAIN, 'object', 'sha'), B),
            ((MAIN, 'object', 'type'), 'tag'), ((MAIN, 'ref'), 'refs/heads/other')]:
            data = deepcopy(fixtures())
            cursor = data
            for key in path[:-1]:
                cursor = cursor[key]
            cursor[path[-1]] = value
            with self.subTest(path=path, value=value), self.assertRaises(ValueError):
                identify(**ENV, get=data.__getitem__)

    def test_merged_gallery_has_distinct_key_and_cannot_request_release_or_partial_qa(self):
        inputs = ENV | dict(tag=TAG, channel='beta', version=TAG[1:]+'+104', artifacts_only=True,
                            smoke=False, resume_run='')
        meta = identify_candidate(**inputs, get=fixtures().__getitem__)
        self.assertEqual(meta, {'captureMode':'merged-candidate-qa','candidatePR':int(PR),
                               'reviewedHead':H,'baseline':B,'channel':'beta','tag':TAG,'sha':M})
        k = lambda d: release_key(d, 'e'*64, 'macos-15')
        self.assertNotEqual(k(meta), k({'captureMode':'candidate-qa','candidatePR':int(PR),'channel':'beta','tag':TAG,'sha':M}))
        self.assertNotEqual(k(meta), k({'release_id':27,'assets':{},'channel':'beta','tag':TAG,'sha':M}))
        for invalid in [dict(artifacts_only=False), dict(channel='stable'), dict(smoke=True),
                        dict(resume_run='12'), dict(version='1.1.1-beta.27+103')]:
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                identify_candidate(**(inputs | invalid), get=lambda _: self.fail('unexpected API'))

    def test_mutation_paths_are_not_reachable_from_new_entries(self):
        flows = ROOT/'.github/workflows'
        for name in ('motion-review.yml','android-native.yml'):
            workflow = (flows/name).read_text()
            for word in ('contents: write', 'actions: write', 'attestations: write', 'id-token: write', 'secrets.',
                         'gh workflow run', 'gh release', 'git push', 'workflow_call:'):
                self.assertNotIn(word, workflow)
            self.assertIn("run: python3 scripts/screenshots/merged_qa.py", workflow)
            self.assertIn('REQUESTED_SHA: ${{ inputs.source_sha }}', workflow)
            self.assertIn('MERGED_PR: ${{ inputs.candidate_pr }}', workflow)
            self.assertIn('persist-credentials: false', workflow)
        android = (flows/'android-native.yml').read_text()
        self.assertIn("group: android-native-${{ github.event_name == 'workflow_dispatch' && github.sha || github.ref }}", android)
        self.assertIn("cancel-in-progress: ${{ github.event_name == 'pull_request' }}", android)
        motion = (flows/'motion-review.yml').read_text()
        self.assertIn("needs.merged_identity.result == 'success'", motion)
        self.assertIn("needs.merged_identity.outputs.baseline || github.event.pull_request.base.sha", motion)
        self.assertIn("side: [baseline, candidate]", motion)
        gallery = (flows/'screenshots.yml').read_text()
        self.assertIn('[[ "$REQUESTED_PENPOT" == false ]]', gallery)
        self.assertIn("needs.plan.outputs.candidate == 'false' && !inputs.candidate_qa && !inputs.artifacts_only", gallery)
        self.assertIn("inputs.penpot && needs.plan.outputs.smoke != 'true' && needs.plan.outputs.candidate == 'false'", gallery)
