"""Regression checks: a superseded run must not replace the live stable source."""
import copy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/release'))
from altstore_feed import release_fingerprint
from feed_publish_guard import INPUTS, current_inputs, current_for_pages
from altstore_feed_test import fixture


class FeedPublishGuardTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.git('init', '-b', 'main')
        for path in INPUTS:
            target = self.root / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(b'original\n')
            self.git('add', path)
        self.git('commit', '-m', 'verified source')
        self.first = self.git('rev-parse', 'HEAD')
        self.release, _, _ = fixture()
        self.fingerprint = release_fingerprint(self.release)

    def git(self, *args):
        return subprocess.run(
            ['git', '-C', str(self.root), '-c', 'user.name=Test', '-c', 'user.email=test@example.com', *args],
            check=True, capture_output=True, text=True,
        ).stdout.strip()

    def change(self, path, text):
        target = self.root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text, encoding='utf-8')
        self.git('add', path)
        self.git('commit', '-m', 'new source')
        return self.git('rev-parse', 'HEAD')

    def ready(self, source, main, reported=None):
        return current_for_pages(self.root, source, main, self.fingerprint,
                                 lambda: self.release if reported is None else reported)

    def test_only_exact_feed_inputs_must_match(self):
        self.assertTrue(self.ready(self.first, self.first))
        unrelated = self.change('README.md', 'unrelated')
        self.assertTrue(self.ready(self.first, unrelated))
        for path in INPUTS:
            before = self.git('rev-parse', 'HEAD')
            changed = self.change(path, 'changed\n')
            with self.subTest(path=path):
                self.assertFalse(self.ready(before, changed))
                self.assertFalse(self.ready(changed, before))
            self.change(path, 'original\n')
        self.assertFalse(current_inputs(self.root, '1' * 40, unrelated))
        self.assertTrue(self.ready(self.first, self.git('rev-parse', 'HEAD')))

    def test_missing_or_symlink_input_fails_closed_even_when_unchanged(self):
        path = INPUTS[-1]
        self.git('rm', path)
        self.git('commit', '-m', 'missing icon')
        missing = self.git('rev-parse', 'HEAD')
        self.assertFalse(current_inputs(self.root, missing, missing))
        (self.root / path).parent.mkdir(parents=True, exist_ok=True)
        (self.root / path).symlink_to('other.png')
        self.git('add', path)
        self.git('commit', '-m', 'untrusted icon')
        alias = self.git('rev-parse', 'HEAD')
        self.assertFalse(current_inputs(self.root, alias, alias))

    def test_latest_release_changed_even_if_no_git_change(self):
        other, _, _ = fixture(tag='v1.1.1', version='1.1.1')
        self.assertFalse(self.ready(self.first, self.first, other))
        replacement = copy.deepcopy(self.release)
        replacement['assets'][0]['digest'] = 'sha256:' + 'f' * 64
        self.assertFalse(self.ready(self.first, self.first, replacement))
        replacement = copy.deepcopy(self.release)
        replacement['assets'][0]['download_count'] = 100
        self.assertTrue(self.ready(self.first, self.first, replacement))
        replacement['prerelease'] = True
        with self.assertRaises(ValueError):
            self.ready(self.first, self.first, replacement)

    def test_stale_source_never_fetches_metadata_and_network_failure_cannot_deploy(self):
        changed = self.change(INPUTS[0], 'new workflow\n')
        get = Mock(side_effect=RuntimeError('network failure'))
        self.assertFalse(current_for_pages(self.root, self.first, changed, self.fingerprint, get))
        get.assert_not_called()
        with self.assertRaises(RuntimeError):
            current_for_pages(self.root, changed, changed, self.fingerprint, get)
        get.assert_called_once_with()
        with self.assertRaises(ValueError):
            current_inputs(self.root, 'main', changed)
        with self.assertRaises(ValueError):
            current_for_pages(self.root, changed, changed, 'bad', get)

    def test_standalone_workflow_preserves_stable_source(self):
        text = (ROOT / '.github/workflows/altstore-feed.yml').read_text(encoding='utf-8')
        for event in ('release:', 'workflow_dispatch:', 'schedule:', 'push:', 'branches: [main]'):
            self.assertIn(event, text)
        self.assertIn('!github.event.release.prerelease && !github.event.release.draft', text)
        self.assertIn('group: journal-pages-production', text)
        self.assertIn('cancel-in-progress: false', text)
        self.assertIn('url: https://eugggeneee.github.io/journal/altstore.json', text)
        self.assertIn('python3 scripts/release/altstore_feed.py "$RUNNER_TEMP/public"', text)
        self.assertIn('= altstore.json', text)
        self.assertIn('verify_icon(Path("assets/brand/altstore-icon.png"))', text)
        self.assertIn('if: steps.freshness.outputs.allowed == \'true\'', text)
        self.assertIn('scripts/release/feed_publish_guard.py', text)
        self.assertEqual(text.count('actions/upload-pages-artifact@'), 1)
        self.assertEqual(text.count('actions/deploy-pages@'), 1)
        self.assertNotIn('uses: ./.github/workflows/', text)
        self.assertNotIn('scripts/build_', text)


if __name__ == '__main__':
    unittest.main()
