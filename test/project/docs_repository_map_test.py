"""Contract tests for the directory map at the deployed Git revision."""
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from docs_repository_map import repository_map_markup


class RepositoryMapTests(unittest.TestCase):
    def test_map_uses_real_paths_and_pins_links(self):
        rev = "a" * 40
        paths = {"lib/ui/a.dart", "lib/ui/b.dart", "lib/main.dart", "docs/справка/page.md", "README.md"}
        with patch("docs_repository_map.tracked_paths", return_value=paths):
            html = repository_map_markup(Path("."), rev, "https://example.invalid/repo")
        self.assertIn(f"/tree/{rev}/lib/ui", html)
        self.assertIn(f"/blob/{rev}/lib/main.dart", html)
        self.assertIn(f"/tree/{rev}/docs/%D1%81%D0%BF%D1%80%D0%B0%D0%B2%D0%BA%D0%B0", html)
        self.assertIn("Отслеживаемых путей: 3", html)
        self.assertNotIn(f"/tree/{rev}/lib/logic", html)
        self.assertIn('href="#graphify-title"', html)

    def test_fragment_does_not_invent_directories_missing_from_tree(self):
        with patch("docs_repository_map.tracked_paths", return_value={"README.md"}):
            html = repository_map_markup(Path("."), "b" * 40, "https://example.invalid/repo")
        self.assertNotIn('class="repo-card repo-app"', html)
        self.assertIn("Корень проекта", html)


if __name__ == "__main__":
    unittest.main()
