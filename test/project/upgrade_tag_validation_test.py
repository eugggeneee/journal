"""Published upgrade tags use the same validated version grammar as Release."""
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class UpgradeTagValidationTest(unittest.TestCase):
    def run_tag(self, tag):
        return subprocess.run([sys.executable, str(ROOT / 'scripts/project/version.py'),
                               'published-tag', tag], capture_output=True, text=True)

    def test_published_versions(self):
        for tag in ('v1.0.0', 'v1.0.3.a2', 'v1.1.1-beta.27', 'v1.0.20-rc.1'):
            with self.subTest(tag=tag):
                self.assertEqual(self.run_tag(tag).returncode, 0)

    def test_reject_invalid_and_unsafe_versions(self):
        for tag in ('v0.0.1', 'v1.0.21', 'v1.0.3.a0', 'v1.0.3-rc.0', 'v1.0.3.a1-beta.1',
                    'v1.0.3+1', 'v1.0.3\n', '../v1.0.3', '--help', 'v1.0.3;exit 0'):
            with self.subTest(tag=tag):
                self.assertNotEqual(self.run_tag(tag).returncode, 0)

    def test_both_upgrade_paths_use_shared_tag_gate(self):
        for path in ('.github/workflows/upgrade.yml', 'scripts/project/check_ios_upgrade.sh'):
            script = (ROOT / path).read_text(encoding='utf-8')
            self.assertIn('python3 scripts/project/version.py published-tag "$tag"', script)


if __name__ == '__main__':
    unittest.main()
