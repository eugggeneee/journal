"""Contract coverage for revision-pinned graphs in the handbook."""
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from docs_dependency_graph import dependency_graph_markup, graph, read_dart_tree


class DocsDependencyGraphTest(unittest.TestCase):
    def test_literal_directives_keep_direction_and_skip_non_code(self):
        files = {
            "lib/main.dart": """
// import 'hidden.dart';
/* nesting /* ignored */ export 'hidden.dart'; */
import "core/main.dart" if (dart.library.io) 'data/host.dart';
export 'package:journal/core/main.dart' show Marker;
part 'part.dart';
final string = '''
import 'hidden.dart';
''';
import 'package:external/main.dart';
""",
            "lib/core/main.dart": "",
            "lib/data/host.dart": "import '../core/main.dart';",
            "lib/part.dart": "part of 'main.dart';",
            "lib/hidden.dart": "",
        }
        got = graph(files)
        self.assertEqual(got["lib/main.dart"], {
            "lib/core/main.dart": {"import", "export"},
            "lib/data/host.dart": {"import"},
            "lib/part.dart": {"part"},
        })
        self.assertEqual(got["lib/data/host.dart"], {"lib/core/main.dart": {"import"}})
        self.assertFalse(got["lib/part.dart"])

    def test_graph_uses_revision_not_worktree(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            (root / "lib/core").mkdir(parents=True)
            main = root / "lib/main.dart"
            main.write_text("import 'core/base.dart';\n", encoding="utf-8")
            (root / "lib/core/base.dart").write_text("", encoding="utf-8")
            (root / "secret.txt").write_text("Not a graph input", encoding="utf-8")

            def git(*args):
                return subprocess.check_output(["git", *args], cwd=root, text=True, stderr=subprocess.DEVNULL).strip()

            git("init", "--quiet")
            git("add", ".")
            git("-c", "user.name=Documentation", "-c", "user.email=docs@example.invalid",
                "-c", "commit.gpgsign=false", "commit", "-m", "Fixture")
            revision = git("rev-parse", "HEAD")
            main.write_text("import 'untracked.dart';\n", encoding="utf-8")
            (root / "lib/untracked.dart").write_text("", encoding="utf-8")
            self.assertEqual(set(read_dart_tree(root, revision)), {"lib/main.dart", "lib/core/base.dart"})
            page = dependency_graph_markup(root, revision, "https://example.invalid/owner/repo")
            self.assertIn(f"/blob/{revision}/lib/core/base.dart", page)
            self.assertIn("Файлов: 2. Направленных связей: 1.", page)
            self.assertNotIn("untracked.dart", page)
            self.assertNotIn("secret.txt", page)
            self.assertIn("<svg", page)
            self.assertIn("Входящие", page)
            self.assertIn("Исходящие", page)
