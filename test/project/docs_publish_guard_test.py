"""Prevent explicit historical reruns from overwriting live documentation."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from docs_publish_guard import current_for_pages


class DocsPublishGuardTests(unittest.TestCase):
    def test_only_graph_bot_snapshot_can_follow_publishing_revision(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)

            def git(*args):
                return subprocess.run(
                    ["git", "-C", work, "-c", "user.name=Test", "-c", "user.email=test@example.com", *args],
                    capture_output=True, check=True, text=True,
                ).stdout.strip()

            def commit(path, value):
                file = root / path
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_text(value, encoding="utf-8")
                git("add", path)
                git("commit", "-m", value)
                return git("rev-parse", "HEAD")

            git("init", "-b", "main")
            first = commit("docs/readme.md", "old")
            bot = commit("graphify/manifest.json", "fresh graph")
            next_source = commit("docs/readme.md", "new")
            self.assertTrue(current_for_pages(root, first, first))
            self.assertTrue(current_for_pages(root, first, bot))
            self.assertFalse(current_for_pages(root, first, next_source))
            self.assertFalse(current_for_pages(root, next_source, first))
            self.assertFalse(current_for_pages(root, "1" * 40, next_source))
            with self.assertRaises(ValueError):
                current_for_pages(root, "main", next_source)


if __name__ == "__main__":
    unittest.main()
