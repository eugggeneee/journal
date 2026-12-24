"""Contract tests for the documentation builder."""
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from build_docs import GROUPS, PageAudit, audit, heading_id, homepage, pagination, public_doc_version, read_page, relative, rewrite


class DocsSiteTests(unittest.TestCase):
    def test_public_footer_version_does_not_claim_local_build_number(self):
        for source, public in (('1.1.1-beta.22+98', '1.1.1-beta.22'), ('1.2.0+123', '1.2.0'), ('1.2.0-rc.2+123', '1.2.0-rc.2'), ('1.2.0.a2+123', '1.2.0.a2'), ('1.2.0', '1.2.0')):
            with self.subTest(source=source):
                self.assertEqual(public_doc_version(source), public)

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

    def test_home_keeps_usable_routes_outside_artwork(self):
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            first = folder / "start.md"
            second = folder / "home-schedule.md"
            for path, title in ((first, "Первый запуск"), (second, "Главная")):
                path.write_text(f"# {title}\n\nОписание.")
            home = read_page(first, "")
            articles = [read_page(p, "user") for p in (first, second)]
            catalog = {key: articles if key == "user" else [] for key in GROUPS}
            html = homepage(home, catalog)
            self.assertIn('<section id="browse"', html)
            self.assertIn('src="assets/figures/journal-cover-expressive.svg"', html)
            self.assertIn('href="user/start/"', html)
            self.assertIn('href="user/home-schedule/"', html)
            self.assertNotIn("<button", html)
            self.assertIn('rel="next" href="../home-schedule/"', pagination(articles[0], articles))
            self.assertIn('rel="prev" href="../start/"', pagination(articles[1], articles))

    def test_internal_source_links_cannot_escape_repository(self):
        with tempfile.TemporaryDirectory() as work:
            path = Path(work) / "first.md"
            path.write_text("# Начало\n\n[Вне репозитория](/etc/passwd)")
            page = read_page(path, "user")
            with self.assertRaises(ValueError):
                rewrite(page, {path: page}, "main")


if __name__ == "__main__":
    unittest.main()
