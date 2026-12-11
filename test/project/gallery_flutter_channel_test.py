"""Verify release channel isolation from Flutter SDK setup in the gallery."""
from pathlib import Path
import re
import unittest


class GalleryFlutterChannelTest(unittest.TestCase):
    def test_beta_does_not_override_flutter_stable(self):
        workflow = (Path(__file__).resolve().parents[2] /
                    '.github/workflows/screenshots.yml').read_text(encoding='utf-8')
        self.assertRegex(workflow, r'(?m)^  GALLERY_CHANNEL: .+inputs\.channel')
        self.assertIsNone(re.search(r'(?m)^\s+CHANNEL:', workflow),
                          'Job env CHANNEL overrides stable in flutter-action')
        self.assertRegex(workflow, r'(?m)^\s+channel: stable\s*$')
        commands = [line for line in workflow.splitlines()
                    if 'scripts/screenshots/pack.py ' in line]
        self.assertTrue(commands)
        self.assertTrue(all('CHANNEL="$GALLERY_CHANNEL"' in line for line in commands))

    def test_only_compatible_release_can_be_captured(self):
        workflow = (Path(__file__).resolve().parents[2] /
                    '.github/workflows/screenshots.yml').read_text(encoding='utf-8')
        self.assertIn('git show "$tag:scripts/screenshots/startup-layout.txt"', workflow)
        self.assertIn('[[ "$layout" != overview-v2 ]]', workflow)
        self.assertIn("needs.plan.outputs.compatible == 'true' &&", workflow)
