import copy
import hashlib
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/project'))
import penpot_index as index


class PenpotIndexTest(unittest.TestCase):
    def setUp(self):
        self.actual = index.read_json(ROOT / 'design/penpot/index.json')
        self.old = copy.deepcopy(self.actual)
        self.old['entries'] = self.old['entries'][:len(index.SEED_ENTRIES)]
        self.old['objects'] = {e['object']: self.old['objects'][e['object']] for e in self.old['entries']}
        self.old['channels'] = {'beta': 'v1.1.1-beta.27/primary', 'stable': None}
        self.data = b'authentic-fixture-bytes'
        self.h = hashlib.sha256(self.data).hexdigest()
        self.obj = {'bytes': len(self.data), 'storage': {'kind': 'release-asset', 'releaseId': 7, 'assetId': 8, 'tag': 'media/penpot/' + self.h, 'name': self.h + '.penpot'}}
        self.entry = {'id': 'v1.1.1/primary', 'tag': 'v1.1.1', 'kind': 'primary', 'object': self.h, 'publication': {'releaseId': 5, 'sourceSha': 'a' * 40, 'capturesSha256': 'b' * 64}}
        self.candidate = {'entry': self.entry, 'object': self.obj}

    def test_seed(self):
        index.validate(self.old)
        self.assertEqual(len(self.old['objects']), 8)
        self.assertEqual(sum(v['bytes'] for v in self.old['objects'].values()), 3348503429)
        self.assertEqual(self.old['channels'], {'beta': 'v1.1.1-beta.27/primary', 'stable': None})

    def test_current_immutable_blobs_and_pointers(self):
        # In ordinary CI the repo root is the checkout. The fixture override
        # is injected only by the independent local test harness.
        index.verify_git(self.actual)

    def test_append_and_retry(self):
        new = index.extend(self.old, self.candidate)
        self.assertEqual(new['channels']['stable'], self.entry['id'])
        self.assertEqual(new['entries'][:-1], self.old['entries'])
        self.assertEqual(index.extend(new, self.candidate), new)
        self.assertIsNone(self.old['channels']['stable'])

    def test_reuse_identical_payload(self):
        new = index.extend(self.old, self.candidate)
        e = dict(self.entry, id='v1.1.2/primary', tag='v1.1.2')
        result = index.extend(new, {'entry': e, 'object': self.obj})
        self.assertEqual(len(result['objects']), len(new['objects']))
        self.assertEqual(result['channels']['stable'], e['id'])

    def test_refuse_mutated_history_or_locator(self):
        new = index.extend(self.old, self.candidate)
        c = copy.deepcopy(self.candidate)
        c['entry']['publication']['releaseId'] = 999
        with self.assertRaises(ValueError):
            index.extend(new, c)
        c = copy.deepcopy(self.candidate)
        c['object']['storage']['assetId'] = 2
        with self.assertRaises(ValueError):
            index.extend(new, c)

    def test_no_new_lfs_or_unverified_publication(self):
        c = copy.deepcopy(self.candidate)
        c['object']['storage'] = {'kind': 'lfs'}
        with self.assertRaises(ValueError):
            index.extend(self.old, c)
        c = copy.deepcopy(self.candidate)
        c['entry']['publication'] = None
        with self.assertRaises(ValueError):
            index.extend(self.old, c)

    def test_stable_icon_revision(self):
        new = index.extend(self.old, self.candidate)
        e = dict(self.entry, id='v1.1.1.a1/primary', tag='v1.1.1.a1')
        updated = index.extend(new, {'entry': e, 'object': self.obj})
        self.assertEqual(updated['channels']['stable'], e['id'])

    def test_history_anchor_and_comparison(self):
        bad = copy.deepcopy(self.old)
        bad['entries'][0]['tag'] = 'v3.4.5-beta.1'
        bad['entries'][0]['id'] = 'v3.4.5-beta.1/primary'
        with self.assertRaises(ValueError):
            index.validate(bad)
        new = index.extend(self.old, self.candidate)
        index.verify_history(self.old, new)
        with self.assertRaises(ValueError):
            index.verify_history(new, self.old)

    def test_missing_object_or_wrong_channel(self):
        bad = copy.deepcopy(self.old)
        bad['entries'][0]['object'] = 'f' * 64
        with self.assertRaises(ValueError):
            index.validate(bad)
        bad = copy.deepcopy(self.old)
        bad['channels']['beta'] = 'v1.1.1-beta.25/primary'
        with self.assertRaises(ValueError):
            index.validate(bad)

    def test_payload_readback_exact_and_no_auth(self):
        s = self.obj['storage']
        asset = {'id': 8, 'name': s['name'], 'state': 'uploaded', 'size': len(self.data), 'digest': 'sha256:' + self.h, 'browser_download_url': index.media_url(s)}
        release = {'id': 7, 'tag_name': s['tag'], 'draft': False, 'published_at': '2026-01-01', 'prerelease': True, 'assets': [asset]}
        def opener(request, **_):
            self.assertNotIn('Authorization', request.headers)
            self.assertEqual(request.full_url, index.media_url(s))
            return io.BytesIO(self.data)
        index.verify_public_asset(self.h, self.obj, api=lambda _: release, opener=opener)
        with self.assertRaises(ValueError):
            index.verify_public_asset(self.h, self.obj, api=lambda _: release, opener=lambda *a, **k: io.BytesIO(b'corrupt'))
        asset['digest'] = 'sha256:' + 'b' * 64
        with self.assertRaises(ValueError):
            index.verify_public_asset(self.h, self.obj, api=lambda _: release, opener=opener)

    def test_release_source_binding(self):
        r = {'id': 5, 'tag_name': self.entry['tag'], 'draft': False, 'published_at': '2026-01-01', 'prerelease': False, 'assets': [{'name': f'Journal-{self.entry["tag"]}-{x}', 'state': 'uploaded', 'size': 1, 'digest': 'sha256:' + 'c' * 64} for x in ('android.apk', 'ios.ipa')]}
        def api(path):
            return r if path.startswith('/releases/') else {'object': {'type': 'commit', 'sha': 'a' * 40}}
        index.verify_public_release(self.entry, api=api)
        r['draft'] = True
        with self.assertRaises(ValueError):
            index.verify_public_release(self.entry, api=api)

    def test_capture_binding_and_atomic_cas(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'captures.json'
            cap = {'schema': 'journal-penpot-app-widget-append-v2', 'identity': {'source': 'a' * 40, 'tag': self.entry['tag']}, 'nativeImageCount': 1, 'widgetImageCount': 1, 'newPages': 1, 'outputSHA256': self.h, 'outputBytes': self.obj['bytes']}
            path.write_text(json.dumps(cap))
            self.entry['publication']['capturesSha256'] = index.digest(path.read_bytes())
            index.verify_capture_manifest(self.entry, self.obj, path)
            cap['outputBytes'] += 1
            path.write_text(json.dumps(cap))
            self.entry['publication']['capturesSha256'] = index.digest(path.read_bytes())
            with self.assertRaises(ValueError):
                index.verify_capture_manifest(self.entry, self.obj, path)
            original = json.dumps(self.old).encode()
            target = Path(d) / 'index.json'
            target.write_bytes(original)
            new = index.extend(self.old, self.candidate)
            with self.assertRaises(ValueError):
                index.commit_index(target, '0' * 64, new)
            self.assertEqual(target.read_bytes(), original)
            index.commit_index(target, index.digest(original), new)
            self.assertEqual(index.read_json(target), new)
            self.assertFalse(target.with_suffix('.json.lock').exists())
            with self.assertRaises(ValueError):
                index.commit_index(target, index.digest(original), self.old)
            self.assertEqual(index.read_json(target), new)

    def test_duplicate_keys_reject(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / 'bad.json'
            p.write_text('{"a": 1, "a": 2}')
            with self.assertRaises(ValueError):
                index.read_json(p)


if __name__ == '__main__':
    unittest.main()
