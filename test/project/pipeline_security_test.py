"""Guard immutable Action pins and read-only workflow checkout policy."""
import re
import unittest
from pathlib import Path

WORKFLOWS = Path(__file__).resolve().parents[2] / '.github/workflows'


class PipelineSecurityTest(unittest.TestCase):
    def test_external_actions_are_pinned_to_full_commit_ids(self):
        for path in sorted(WORKFLOWS.glob('*.yml')):
            for action in re.findall(r'^\s*(?:-\s*)?uses:\s+([^\s#]+)', path.read_text(), re.M):
                with self.subTest(path=path.name, action=action):
                    if action.startswith('./.github/workflows/'):
                        self.assertTrue((path.parent / Path(action).name).is_file())
                    else:
                        self.assertRegex(action, r'^[^\s@]+@[0-9a-f]{40}$')

    def test_read_only_jobs_do_not_persist_checkout_credentials(self):
        for name in ('ci', 'native-icons', 'upgrade', 'graph', 'readme-badges'):
            path = WORKFLOWS / f'{name}.yml'
            blocks = re.findall(r'^      - uses: actions/checkout[^\n]*\n(.*?)(?=^      - |\Z)',
                                path.read_text(), re.M | re.S)
            self.assertTrue(blocks, name)
            for block in blocks:
                self.assertIn('persist-credentials: false', block, name)


if __name__ == '__main__':
    unittest.main()
