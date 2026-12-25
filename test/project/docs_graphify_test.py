"""Freshness and full-fidelity export tests for the documentation Graphify explorer."""
import gzip
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from docs_graphify import digest, equivalent_live_snapshot, graphify_markup, project_graph, publish_graphify, read_snapshot

OLD, SITE = "a" * 40, "b" * 40
FILES = {"lib/main.dart": "c" * 40}
FULL = {
    "nodes": [
        {"id": "file:lib/main.dart", "label": "lib/main.dart", "source_file": "lib/main.dart", "file_type": "file"},
        {"id": "entity", "label": "main", "source_file": "lib/main.dart", "file_type": "function"},
    ],
    "links": [{"source": "file:lib/main.dart", "target": "entity", "relation": "contains"}],
}


def fixture(root):
    folder = root / "graphify"
    folder.mkdir()
    raw = gzip.compress(project_graph.encode(FULL), mtime=0)
    (folder / "graph.json.gz").write_bytes(raw)
    (folder / "manifest.json").write_text(json.dumps({
        "commit": OLD, "files": FILES, "tool": "graphifyy 0.9.122",
        "date": "2026-01-01T00:00:00Z",
        "graphSHA256": digest(raw), "treeSHA256": digest(project_graph.encode(FILES)),
    }), encoding="utf-8")


class DocsGraphifyTests(unittest.TestCase):
    def test_graphify_entity_ids_do_not_depend_on_the_extraction_root(self):
        a_root, b_root = 'tmp_journal_graph_abcd', 'workspace_long_path_journal_graph_efgh'
        unchanged = 'x' + a_root + '_other'  # not a complete root component

        def fixture_ids(root):
            leading = root + '_lib_library_method'
            nested = 'lib_part_dart_' + root + '_lib_library_getter'
            nodes = {key: {'id': key, 'label': label, 'source_file': 'lib/part.dart'}
                     for key, label in ((leading, 'method'), (nested, 'getter'), (unchanged, 'other'))}
            edges = {(leading, nested, 'defines'), (nested, leading, 'calls')}
            return nodes, edges

        a, a_edges = fixture_ids(a_root)
        b, b_edges = fixture_ids(b_root)
        ca, ea = project_graph.canonicalize_entity_ids(a, a_edges, a_root)
        cb, eb = project_graph.canonicalize_entity_ids(b, b_edges, b_root)
        self.assertEqual(len(ca), len(a))
        self.assertEqual(len(ea), len(a_edges))
        self.assertEqual(ca[unchanged], a[unchanged])
        self.assertEqual(ca, cb)
        self.assertEqual(ea, eb)
        method = 'journal_source_lib_library_method'
        getter = 'lib_part_dart_journal_source_lib_library_getter'
        self.assertEqual(set(ca), {method, getter, unchanged})
        self.assertEqual(ea, {(method, getter, 'defines'), (getter, method, 'calls')})
        self.assertEqual(a[a_root + '_lib_library_method']['id'], a_root + '_lib_library_method')

    def test_graphify_root_canonicalization_fails_closed_on_id_collision(self):
        root = 'tmp_journal_graph_abcd'
        for ids in ((root + '_method', 'journal_source_method'), ('file:lib/main.dart',)):
            with self.subTest(ids=ids):
                nodes = {key: {'id': key} for key in ids}
                with self.assertRaisesRegex(ValueError, 'collide'):
                    project_graph.canonicalize_entity_ids(nodes, set(), root)
        with self.assertRaisesRegex(ValueError, 'Empty'):
            project_graph.canonicalize_entity_ids({}, set(), '')

    def test_equivalent_tree_keeps_every_real_node_and_link_and_both_revisions(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            fixture(root)
            output = root / "public"
            with patch.object(project_graph, "inventory", return_value=FILES), \
                 patch.object(project_graph, "generate", side_effect=AssertionError("needless regeneration")):
                m = publish_graphify(root, output, SITE, strict=True)
            folder = output / "assets" / "graphify"
            self.assertEqual(json.loads((folder / "snapshot.json").read_bytes()), FULL)
            self.assertEqual(gzip.decompress((folder / "snapshot.json.gz").read_bytes()),
                             (folder / "snapshot.json").read_bytes())
            self.assertEqual((m["revision"], m["graphRevision"], m["treeMatches"]), (SITE, OLD, True))
            self.assertEqual(digest((folder / "snapshot.json.gz").read_bytes()), m["sha256"])
            self.assertEqual(digest((folder / "snapshot.json").read_bytes()), m["jsonSha256"])
            self.assertNotIn("files", m)

    def test_repeat_graph_publication_skips_only_equal_tree_and_public_bytes(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            fixture(root)
            with patch.object(project_graph, "inventory", return_value=FILES):
                live = publish_graphify(root, root / "public", SITE, strict=True)
                self.assertTrue(equivalent_live_snapshot(root, SITE, live))
                self.assertFalse(equivalent_live_snapshot(root, SITE, dict(live, jsonSha256="b" * 64)))
                self.assertFalse(equivalent_live_snapshot(root, SITE, dict(live, treeSha256="b" * 64)))
                self.assertFalse(equivalent_live_snapshot(root, SITE, {}))
                self.assertFalse(equivalent_live_snapshot(root, SITE, dict(live, treeMatches=False)))
            with patch.object(project_graph, "inventory", return_value={"lib/main.dart": "d" * 40}):
                self.assertFalse(equivalent_live_snapshot(root, SITE, live))

    def test_stale_preview_is_labeled_and_release_fails_closed(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            fixture(root)
            with patch.object(project_graph, "inventory", return_value={"lib/main.dart": "d" * 40}), \
                 patch("docs_graphify.shutil.which", return_value=None):
                m = publish_graphify(root, root / "preview", SITE)
                self.assertFalse(m["treeMatches"])
                html = graphify_markup("../../", "https://example.invalid/owner/repo", m)
                self.assertIn("не соответствует коммиту сайта", html)
                self.assertIn(f'href="../../assets/graphify/snapshot.json.gz?v={m["jsonSha256"]}"', html)
                with self.assertRaises(RuntimeError):
                    publish_graphify(root, root / "release", SITE, strict=True)
                self.assertFalse((root / "release").exists())
            (root / "graphify/graph.json.gz").write_bytes(b"corrupted")
            self.assertIsNone(read_snapshot(root))

    def test_stale_snapshot_regenerates_exact_requested_revision(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            fixture(root)
            files = {"lib/main.dart": "d" * 40}
            with patch.object(project_graph, "inventory", return_value=files), \
                 patch("docs_graphify.shutil.which", return_value="/usr/local/bin/graphify"), \
                 patch.object(project_graph, "generate", return_value=FULL) as generate, \
                 patch("docs_graphify.subprocess.check_output", return_value="2026-01-02T00:00:00Z"):
                m = publish_graphify(root, root / "release", SITE, strict=True)
            generate.assert_called_once_with(SITE, files)
            self.assertEqual(m["graphRevision"], SITE)
            self.assertTrue(m["treeMatches"])
