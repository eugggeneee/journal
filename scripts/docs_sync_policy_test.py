"""Documentation impact and reproducibility regression tests. No network or Flutter."""
import json
from pathlib import Path
import tempfile
import unittest

from docs_sync_facts import generate, one, widget_kinds
from docs_sync_policy import check_impact, fingerprint, git, review_ok


class ImpactTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        git(self.root, 'init', '-q')
        files = {
            'lib/ui/home/home_page.dart': 'class Home {}\n',
            'scripts/widgets/Widgets.kt': 'class Panel\n',
            'lib/data/store.dart': 'class Store {}\n',
            'docs/handbook/user/home-schedule.md': '# Дом\n\nПервой показана текущая пара в расписании.\n',
            'docs/handbook/engineering/native-widgets.md': '# Виджеты\n\nНа карточке отображается расписание текущего дня.\n',
            'test/ui/home_test.dart': 'void main() {}\n',
            'pubspec.yaml': "version: 1.0.0+1\ndependencies:\n  http: ^1.0.0\n",
            '.github/workflows/ci.yml': 'name: CI\njobs:\n  test:\n    steps:\n      - uses: actions/checkout@abc123 # v4\n',
        }
        for p, text in files.items():
            self.put(p, text)
        git(self.root, 'add', '.')
        git(self.root, '-c', 'user.name=Docs Test', '-c', 'user.email=test@example.com',
            'commit', '-qm', 'base')
        self.base = git(self.root, 'rev-parse', 'HEAD').decode().strip()

    def put(self, path, text):
        p = self.root / path
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding='utf-8')

    def check(self):
        return check_impact(self.base, self.root)

    def test_ui_change_needs_user_documentation(self):
        self.put('lib/ui/home/home_page.dart', 'class Day {}\n')
        self.assertIn('schedule:', self.check()[0])
        self.put('docs/handbook/user/home-schedule.md', '# Дом\n\nСначала показана следующая пара при свободном окне.\n')
        self.assertEqual(self.check(), [])

    def test_comment_only_does_not_count(self):
        self.put('lib/ui/home/home_page.dart', 'class Day {}\n')
        with (self.root / 'docs/handbook/user/home-schedule.md').open('a') as f:
            f.write('\n<!-- ticket 100 -->\nДата обновления: 2026-01-01\n')
        self.assertIn('schedule:', self.check()[0])

    def test_different_domains_cannot_satisfy_each_other(self):
        self.put('lib/ui/home/home_page.dart', 'class Day {}\n')
        self.put('scripts/widgets/Widgets.kt', 'class FuturePanel\n')
        self.put('docs/handbook/user/home-schedule.md', '# Дом\n\nСписок пар стал короче и точнее.\n')
        errors = self.check()
        self.assertEqual(len(errors), 1)
        self.assertIn('widgets:', errors[0])

    def test_delete_article_does_not_waive_the_duty(self):
        (self.root / 'docs/handbook/user/home-schedule.md').unlink()
        (self.root / 'lib/ui/home/home_page.dart').unlink()
        self.assertIn('schedule:', self.check()[0])

    def test_untracked_new_source_needs_an_article(self):
        self.put('lib/ui/home/new_card.dart', 'class Card {}\n')
        self.assertIn('lib/ui/home/new_card.dart', self.check()[0])

    def test_docs_only_and_dependency_pins(self):
        self.put('docs/handbook/user/new.md', 'Обычная правка руководства.\n')
        self.put('pubspec.lock', 'locked\n')
        self.put('pubspec.yaml', "version: 1.0.1+2\ndependencies:\n  http: ^1.1.1\n")
        self.put('.github/workflows/ci.yml', 'name: CI\njobs:\n  test:\n    steps:\n      - uses: actions/checkout@def456 # v5\n')
        self.assertEqual(self.check(), [])
        self.put('pubspec.yaml', 'version: 1.0.1+2\ndependencies:\n  completely_new: ^1.1.1\n')
        self.assertIn('delivery:', self.check()[0])
        self.put('.github/workflows/ci.yml', 'name: CI\njobs:\n  test:\n    steps:\n      - uses: other/checkout@def456\n')
        self.assertIn('.github/workflows/ci.yml', self.check()[0])

    def test_review_is_bound_to_exact_content_and_evidence(self):
        path = 'lib/ui/home/home_page.dart'
        self.put(path, 'class Day {}\n')
        digest = fingerprint(self.root, self.base, [path])
        receipt = dict(domain='schedule', fingerprint=digest, reason='Состав и порядок вкладок остались прежними, меняется только внутреннее имя.',
                       evidence=['test/ui/home_test.dart'])
        self.put('.github/docs-reviews/tab-rename.json', json.dumps(receipt))
        self.assertEqual(self.check(), [])
        self.assertFalse(review_ok(self.root, dict(receipt, evidence=['test/../../outside']), 'schedule', digest))
        self.assertFalse(review_ok(self.root, dict(receipt, reason='ок'), 'schedule', digest))
        self.put(path, 'class Tomorrow {}\n')
        self.assertIn('schedule:', self.check()[0])


class FactsTests(unittest.TestCase):
    def test_same_revision_is_byte_identical(self):
        first = generate()
        self.assertEqual(first, generate())
        for title in ('## Карта интерфейса', '## Сборка и данные', '## Виджеты', '## Процессы GitHub Actions'):
            self.assertIn(title, first)

    def test_widget_inventory_uses_the_real_enum_without_silently_skipping_a_kind(self):
        src = "enum JournalWidgetKind { now('Сейчас'), tasks('Задания'); }"
        self.assertEqual(widget_kinds(src), [('now', 'Сейчас'), ('tasks', 'Задания')])
        for bad in (src.replace("tasks('Задания')", "tasks(notALiteral)"), src.replace('tasks(', 'now(')):
            with self.assertRaises(ValueError):
                widget_kinds(bad)

    def test_source_disappearing_or_becoming_ambiguous_is_an_error(self):
        for text in ('foo', 'xxx'):
            with self.assertRaises(ValueError):
                one(r'(x)', text, 'test')


if __name__ == '__main__':
    unittest.main()
