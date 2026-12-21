"""Contract tests for the documentation builder."""
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from build_docs import PageAudit, audit, heading_id, read_page, relative, rewrite


class DocsSiteTests(unittest.TestCase):
    def test_headings_keep_cyrillic_are_unique_and_html_stays_inert(self):
        with tempfile.TemporaryDirectory() as work:
            path = Path(work) / "install.md"
            path.write_text("# Установка\n\nТекст.\n\n## Звонки!\n\n## Звонки?\n\n<script>alert(1)</script>")
            page = read_page(path, "user")
            self.assertEqual(page.title, "Установка")
            self.assertEqual(page.summary, "Текст.")
            self.assertEqual(page.headings, [(2, "Звонки!", "звонки"), (2, "Звонки?", "звонки-2")])
            self.assertFalse(any(t.type == "html_block" for t in page.tokens))
            self.assertEqual(heading_id("Данные — iOS 26"), "данные--ios-26")

    def test_relative_urls_are_compatible_with_github_project_pages(self):
        with tempfile.TemporaryDirectory() as work:
            path = Path(work) / "first.md"
            path.write_text("# Начало\n\nОписание.")
            first = read_page(path, "user")
            home = read_page(path, "")
            self.assertEqual(relative(home, first), "user/first/")
            self.assertEqual(relative(first, home), "../../")

    def test_audit_catches_bad_links_and_duplicate_ids(self):
        with tempfile.TemporaryDirectory() as work:
            directory = Path(work)
            (directory / "index.html").write_text('<h1 id="а">Журнал</h1><a href="#%D0%B0">Журнал</a>')
            audit(directory)
            (directory / "index.html").write_text('<h1>Журнал</h1><a href="missing/">Журнал</a>')
            with self.assertRaisesRegex(ValueError, "broken site URL"):
                audit(directory)
            with self.assertRaisesRegex(ValueError, "duplicate HTML id"):
                PageAudit().feed('<p id="a"></p><p id="a"></p>')

    def test_internal_source_links_cannot_escape_repository(self):
        with tempfile.TemporaryDirectory() as work:
            path = Path(work) / "first.md"
            path.write_text("# Начало\n\n[Вне репозитория](/etc/passwd)")
            page = read_page(path, "user")
            with self.assertRaises(ValueError):
                rewrite(page, {path: page}, "main")


if __name__ == "__main__":
    unittest.main()
