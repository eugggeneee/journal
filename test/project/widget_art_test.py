import json
from pathlib import Path
import runpy
import unittest


class WidgetArtTest(unittest.TestCase):
    def test_preview_has_the_same_paths_as_native_countdown(self):
        root = Path(__file__).resolve().parents[2]
        native = runpy.run_path(str(root / 'scripts/widgets/art.py'))
        preview = json.loads((root / 'assets/widgets/countdown.json').read_text())
        self.assertEqual(preview, native['illustration']('countdown'))
        for row in preview:
            self.assertIn(row[0], range(6))
            self.assertEqual(len(row) % 2, 0)
