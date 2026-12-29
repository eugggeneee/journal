"""Current-only retention checks. Exact historical snapshot tests live at the pinned old revision."""
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


class PenpotTest(unittest.TestCase):
    def test_archived_payloads_not_retained(self):
        catalogue = json.loads((ROOT / "design/penpot/index.json").read_text())
        self.assertEqual(catalogue["schema"], 2)
        paths = {e["storage"]["path"] for e in catalogue["channels"].values()
                 if e and e["storage"]["kind"] == "lfs"}
        self.assertEqual({p.relative_to(ROOT).as_posix() for p in (ROOT / "design/penpot").glob("*.penpot")}, paths)
        self.assertTrue(all(e["notes"] and "storage" not in e for e in catalogue["archive"]))
        self.assertEqual(len(catalogue["channels"]), 2)
