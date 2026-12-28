"""Keep the engineering graph reproducible independently of any website."""

import contextlib
import gzip
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('project_graph', ROOT / 'scripts/project/graph.py')
GRAPH = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(GRAPH)


def _tree(*paths):
    return ''.join(f'100644 blob {i:040x}\t{name}\0' for i, name in enumerate(paths, 1)).encode()


class ProjectGraphTest(unittest.TestCase):
    def test_inventory_excludes_only_machine_outputs_and_legacy_generated_report(self):
        # On an old tag the viewer and its README were *inputs*, not outputs.
        paths = ('app.dart', 'graphify/README.md', 'graphify/index.html',
                 'graphify/graph.json.gz', 'graphify/manifest.json', 'graphify/REPORT.md')
        with patch.object(GRAPH, 'git', return_value=_tree(*paths)):
            self.assertEqual(list(GRAPH.inventory('historical-tag')), list(paths[:3]))
        with patch.object(GRAPH, 'git', return_value=_tree('app.dart', *paths[-3:-1])):
            self.assertEqual(list(GRAPH.inventory('HEAD')), ['app.dart'])

    def test_only_machine_outputs_are_written_and_their_hash_is_checked(self):
        files = {'app.dart': '0' * 40}
        graph = {'directed': True, 'multigraph': False,
                 'nodes': [{'id': 'file:app.dart', 'label': 'app.dart',
                            'source_file': 'app.dart', 'file_type': 'file'}], 'links': []}
        commit = 'a' * 40

        def fake_git(*args):
            if args[0] == 'rev-parse':
                return (commit + '\n').encode()
            if args[0] == 'show':
                return b'2026-01-02T03:04:05+00:00\n'
            raise AssertionError(args)

        with tempfile.TemporaryDirectory() as temp:
            dest = Path(temp) / 'graphify'
            with patch.object(GRAPH, 'DEST', dest), \
                 patch.object(GRAPH, 'inventory', return_value=files), \
                 patch.object(GRAPH, 'git', side_effect=fake_git), \
                 patch.object(GRAPH, 'generate', return_value=graph) as generate, \
                 contextlib.redirect_stdout(io.StringIO()):
                with patch.object(sys, 'argv', ['graph.py']):
                    GRAPH.main()
                generate.assert_called_once_with(commit, files)
                self.assertEqual(sorted(p.name for p in dest.iterdir()), ['graph.json.gz', 'manifest.json'])
                packed = (dest / 'graph.json.gz').read_bytes()
                manifest = json.loads((dest / 'manifest.json').read_bytes())
                self.assertEqual(json.loads(gzip.decompress(packed)), graph)
                self.assertEqual(manifest['commit'], commit)
                self.assertEqual(manifest['files'], files)
                self.assertEqual(manifest['graphSHA256'], hashlib.sha256(packed).hexdigest())
                with patch.object(sys, 'argv', ['graph.py', '--check']):
                    GRAPH.main()
                    (dest / 'graph.json.gz').write_bytes(packed + b'altered')
                    with self.assertRaises(AssertionError):
                        GRAPH.main()
                    (dest / 'graph.json.gz').write_bytes(packed)
                    manifest['files'] = {**files, 'unexpected.dart': '1' * 40}
                    (dest / 'manifest.json').write_text(json.dumps(manifest), encoding='utf-8')
                    with self.assertRaises(AssertionError):
                        GRAPH.main()

    def test_graph_workflow_upload_and_publish_exclusively_machine_outputs(self):
        workflow = (ROOT / '.github/workflows/graph.yml').read_text(encoding='utf-8')
        self.assertIn('for file in graph.json.gz manifest.json; do', workflow)
        self.assertIn('git add -- graphify/graph.json.gz graphify/manifest.json\n', workflow)
        self.assertIn('if [[ "$(git rev-parse HEAD)" != "$SOURCE_SHA" ]]', workflow)
        self.assertIn('python3 scripts/project/graph.py --check', workflow)
        self.assertNotIn('REPORT.md', workflow)
        self.assertNotIn('index.html', workflow)
        self.assertNotIn('README.md', workflow)


if __name__ == '__main__':
    unittest.main()
