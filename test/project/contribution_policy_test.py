"""Protect owner-only source governance while retaining verified delivery jobs."""

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
WORKFLOWS = ROOT / '.github' / 'workflows'


def workflow_paths():
    return sorted([*WORKFLOWS.glob('*.yml'), *WORKFLOWS.glob('*.yaml')])


class ContributionPolicyTest(unittest.TestCase):
    def test_owner_is_the_only_codeowner(self):
        rules = [
            line.strip()
            for line in (ROOT / '.github' / 'CODEOWNERS').read_text(encoding='utf-8').splitlines()
            if line.strip() and not line.lstrip().startswith('#')
        ]
        self.assertEqual(rules, ['* @eugggeneee'])

    def test_workflows_do_not_create_or_push_git_commits(self):
        forbidden = re.compile(
            r'\bgit\s+(?:commit|push)\b|\bgit\s+config\s+user\.(?:name|email)\b|'
            r'Co-authored-by\s*:|github-actions\[bot\]',
            re.IGNORECASE,
        )
        for path in workflow_paths():
            with self.subTest(workflow=path.name):
                content = path.read_text(encoding='utf-8')
                self.assertIsNone(forbidden.search(content))

    def test_write_permission_reserved_for_delivery_assets(self):
        allowed = {'release.yml', 'palette-galleries.yml'}
        actual = {
            path.name
            for path in workflow_paths()
            if re.search(r'^\s*contents:\s*write\b', path.read_text(encoding='utf-8'), re.MULTILINE)
        }
        self.assertEqual(actual, allowed)


if __name__ == '__main__':
    unittest.main()
