"""Candidate gallery provenance and explicit no-publication barriers."""
from copy import deepcopy
from pathlib import Path
import sys
import unittest
import re

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/screenshots'))
from app_candidate import identify_candidate
from app_release import release_key

SHA = 'a' * 40
REPO = 'owner/journal'
PR = '7'
BRANCH = 'feature/beta.27'
TAG = 'v1.1.1-beta.27'


def inputs():
    return dict(repository=REPO, event='workflow_dispatch',
                ref='refs/heads/' + BRANCH, event_sha=SHA, source=SHA,
                recipe=SHA, tag=TAG, channel='beta', pr=PR,
                version='1.1.1-beta.27+103', artifacts_only=True,
                smoke=False, resume_run='')


def pull():
    return {'number': int(PR), 'state': 'open',
            'head': {'sha': SHA, 'ref': BRANCH, 'repo': {'full_name': REPO}},
            'base': {'ref': 'main', 'repo': {'full_name': REPO}}}


def resolve(data=None, **changes):
    calls = []
    def get(path):
        calls.append(path)
        assert path == 'pulls/' + PR
        return pull() if data is None else data
    result = identify_candidate(**(inputs() | changes), get=get)
    return result, calls


class CandidateQA(unittest.TestCase):
    def test_explicit_same_repo_exact_pr_no_release_lookup(self):
        meta, calls = resolve()
        self.assertEqual(calls, ['pulls/7'])
        self.assertEqual(meta, {'captureMode': 'candidate-qa', 'candidatePR': 7,
                               'channel': 'beta', 'tag': TAG, 'sha': SHA})
        self.assertNotEqual(release_key(meta, 'c' * 64, 'macos-15'),
                            release_key({'channel': 'beta', 'tag': TAG, 'sha': SHA,
                                         'release_id': 27, 'assets': {}}, 'c' * 64, 'macos-15'))

    def test_wrong_input_never_resolves(self):
        for change in ({'event': 'pull_request'}, {'artifacts_only': False},
                       {'smoke': True}, {'resume_run': '999'}, {'pr': ''}, {'pr': '../7'},
                       {'source': 'b' * 40}, {'event_sha': 'b' * 40}, {'recipe': 'b' * 40},
                       {'ref': 'refs/heads/main'}, {'ref': 'refs/tags/' + TAG},
                       {'channel': 'stable'}, {'tag': ''}, {'tag': 'v1.1.1'},
                       {'version': '1.1.1-beta.26+102'}, {'version': '1.1.1-beta.27'}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                identify_candidate(**(inputs() | change), get=lambda _: self.fail('unexpected API'))

    def test_wrong_pr_identity_rejected(self):
        for path, value in ((('state',), 'closed'), (('number',), 8),
                            (('head', 'sha'), 'b' * 40), (('head', 'ref'), 'other'),
                            (('head', 'repo', 'full_name'), 'fork/journal'),
                            (('base', 'repo', 'full_name'), 'other/journal'),
                            (('base', 'ref'), 'develop')):
            data = deepcopy(pull()); current = data
            for key in path[:-1]:
                current = current[key]
            current[path[-1]] = value
            with self.subTest(path=path), self.assertRaises(ValueError):
                resolve(data=data)

    def test_no_candidate_publication_or_resume_path(self):
        source = (ROOT / '.github/workflows/screenshots.yml').read_text()
        prefix, job_section = source.split('\njobs:\n', 1)
        self.assertIn('\npermissions:\n  contents: read\n', prefix)
        parts = re.split(r'^  ([a-z_]+):\n', job_section, flags=re.M)
        jobs = dict(zip(parts[1::2], parts[2::2]))
        writes = [name for name, job in jobs.items() if 'contents: write' in job]
        self.assertEqual(writes, [])
        self.assertIn('app_archive.py seal-owner', jobs['publish'])
        self.assertIn('name: gallery-owner-handoff', jobs['publish'])
        self.assertNotIn('gh auth setup-git', jobs['publish'])
        self.assertIn('pull-requests: read', jobs['plan'])
        publish_guard = next(line for line in jobs['publish'].splitlines() if line.startswith('    if:'))
        self.assertIn("needs.plan.outputs.candidate == 'false'", publish_guard)
        self.assertIn('!inputs.candidate_qa', publish_guard)
        self.assertIn('!inputs.artifacts_only', publish_guard)
        self.assertIn('"$CANDIDATE" == false && "$GITHUB_EVENT_NAME" != pull_request', source)
        for job, artifact in [('assemble', 'normalized-gallery'), ('android_gallery', 'normalized-android')]:
            upload = jobs[job].split('name: ' + artifact, 1)[0].rsplit('- uses: ', 1)[-1]
            self.assertIn("needs.plan.outputs.candidate == 'false'", upload)
        self.assertIn('scripts/screenshots/app_candidate.py', source)
        self.assertIn('git show "$SOURCE_SHA:scripts/screenshots/startup-layout.txt"', source)
        self.assertIn('git show "$tag:scripts/screenshots/startup-layout.txt"', source)
        self.assertIn('[[ "$(git rev-parse "$tag^{commit}")" == "$SOURCE_SHA" ]]', source)
        self.assertIn('scripts/screenshots/app_release.py', source)
        self.assertIn('app_capture.py complete --platform ios', source)
        self.assertIn('app_capture.py complete --platform android', source)

    def test_gallery_png_dependencies_precede_every_capture_restore_and_verification(self):
        # Full candidate artwork proof decodes PNG pixels even when no
        # legacy public pack is built. The earlier conditional late install
        # failed on the actual 7eca02a Android gallery merge job.
        requirements = (ROOT / 'scripts/screenshots/requirements.txt').read_text().splitlines()
        self.assertIn('Pillow==13.0.0', requirements)
        installer = 'name: Подготовить зависимости точной проверки PNG'
        recipes = {
            'screenshots.yml': {
                'capture': ['app_restore.py --run', 'app_ios_run.py --app'],
                'assemble': ['app_capture.py complete --platform ios', 'app_capture.py legacy --platform ios', 'pack.py build', 'pack.py verify-publication'],
                'android_gallery': ['app_capture.py complete --platform android', 'android_gallery.py originals'],
                'publish': ['app_archive.py seal-owner originals'],
            },
            'app-android-screens.yml': {
                'capture': ['app_restore.py --run', 'android_app_stock.py download', 'android_app_entry.sh', 'app_capture.py seal'],
            },
        }
        for recipe, wanted in recipes.items():
            source = (ROOT / '.github/workflows' / recipe).read_text()
            parts = re.split(r'^  ([a-z_]+):\n', source.split('\njobs:\n', 1)[1], flags=re.M)
            jobs = dict(zip(parts[1::2], parts[2::2]))
            for name, commands in wanted.items():
                with self.subTest(recipe=recipe, job=name):
                    job = jobs[name]
                    self.assertEqual(job.count(installer), 1)
                    steps = re.split(r'^      - ', job, flags=re.M)
                    step = next(s for s in steps if s.startswith(installer))
                    self.assertIn('python3 -m venv "$RUNNER_TEMP/gallery-venv"', step)
                    self.assertIn('"$RUNNER_TEMP/gallery-venv/bin/python3" -m pip install --quiet -r scripts/screenshots/requirements.txt', step)
                    self.assertIn("-c 'from PIL import Image, ImageStat'", step)
                    self.assertIn('echo "$RUNNER_TEMP/gallery-venv/bin" >> "$GITHUB_PATH"', step)
                    self.assertNotIn('\n        if:', step)
                    self.assertNotIn('continue-on-error', step)
                    self.assertEqual(job.count('pip install'), 1)
                    for command in commands:
                        self.assertLess(job.index(installer), job.index(command), command)


if __name__ == '__main__':
    unittest.main()
