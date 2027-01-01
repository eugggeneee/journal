"""Offline publication validator tests; data-only fixtures require no Pillow."""
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import sys
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/screenshots'))
from pack import FIXTURE, SCHEMA, check_legacy, digest, media_names, names, readme, recipe_hashes, validate_publication


class GalleryPublicationTest(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        state = patch.dict(os.environ, {'CHANNEL': 'beta'})
        state.start()
        self.addCleanup(state.stop)
        self.ids = json.loads((ROOT / 'assets/icons/icons.json').read_text())
        self.scenes = names(self.ids)
        self.commit = 'a' * 40
        self.tag = 'v9.9.9-beta.1'
        device = {'model': 'iPhone 17', 'environment': 'iOS Simulator',
                  'os': '26.2', 'width': 1206, 'height': 2622}
        files = {}
        for rel in media_names(self.scenes):
            path = self.root / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b'checked elsewhere by the renderer')
            files[rel] = digest(path)
        self.put_json('build.json', {'version': self.tag[1:], 'buildNumber': '1',
                                    'commit': self.commit, 'rebuiltAt': '2026-01-01T00:00:00+00:00'})
        self.put_json('manifest.json', {**recipe_hashes(self.scenes), 'buildSHA256': digest(self.root/'build.json'),
                                       'spec': SCHEMA, 'fixture': FIXTURE, 'channel': 'beta',
                                       'tag': self.tag, 'commit': self.commit, 'group': '0000',
                                       'scenes': self.scenes, 'devices': {'ios': device}, 'files': files})
        (self.root/'README.md').write_text(readme(self.tag, device), encoding='utf-8')

    def put_json(self, name, data):
        (self.root/name).write_text(json.dumps(data), encoding='utf-8')

    def valid(self):
        return validate_publication(self.root, self.tag, self.ids, self.commit)

    def test_exact_inventory_without_renderer(self):
        self.assertEqual(len(media_names(self.scenes)), 409)
        self.assertTrue(self.valid())

    def test_wrong_commit_or_channel(self):
        self.assertFalse(validate_publication(self.root, self.tag, self.ids, 'b'*40))
        with patch.dict(os.environ, {'CHANNEL': 'stable'}):
            self.assertFalse(self.valid())

    def test_changed_frame_or_readme(self):
        sample = next(iter(media_names(self.scenes)))
        old = (self.root/sample).read_bytes()
        (self.root/sample).write_bytes(b'different fixture')
        self.assertFalse(self.valid())
        (self.root/sample).write_bytes(old)
        (self.root/'README.md').write_text('Different readme')
        self.assertFalse(self.valid())

    def test_unlisted_file_and_symlink_are_rejected(self):
        extra = self.root/'extra.txt'
        extra.write_text('extra')
        self.assertFalse(self.valid())
        extra.unlink()
        sample = self.root/next(iter(media_names(self.scenes)))
        other = self.root/next(rel for rel in media_names(self.scenes) if self.root/rel != sample)
        sample.unlink()
        sample.symlink_to(other)
        self.assertFalse(self.valid())


    def test_new_stable_pack_requires_both_fans_and_bound_provenance(self):
        import readme_fan as fan
        self.tag = 'v9.9.9'
        manifest = json.loads((self.root / 'manifest.json').read_text())
        self.put_json('build.json', {'version': self.tag[1:], 'buildNumber': '1',
                                    'commit': self.commit, 'rebuiltAt': '2026-01-01T00:00:00+00:00'})
        manifest.update(channel='stable', tag=self.tag, buildSHA256=digest(self.root / 'build.json'))
        self.put_json('manifest.json', manifest)
        (self.root / 'README.md').write_text(readme(self.tag, manifest['devices']['ios']), encoding='utf-8')
        with patch.dict(os.environ, {'CHANNEL': 'stable'}):
            # Existing historical packs remain readable but a new publication
            # without both fans must fail before advancing the stable pointer.
            self.assertTrue(check_legacy(self.root, self.tag, self.commit))
            self.assertFalse(self.valid())
            proof = fan.binding(self.root, manifest, self.tag, self.commit)
            proof['outputs'] = {}
            for rel in sorted(fan.OUTPUTS):
                data = ('renderer-verified fixture ' + rel).encode()
                (self.root / rel).write_bytes(data)
                sha = manifest['files'][rel] = digest(self.root / rel)
                proof['outputs'][rel] = {'sha256': sha, 'bytes': len(data)}
            self.put_json(fan.PROVENANCE, proof)
            manifest['files'][fan.PROVENANCE] = digest(self.root / fan.PROVENANCE)
            self.put_json('manifest.json', manifest)
            self.assertTrue(self.valid())
            self.assertTrue(check_legacy(self.root, self.tag, self.commit))
            # Rehashing a forged provenance alone cannot bind it to a new stable build.
            proof['tag'] = 'v9.9.8'
            self.put_json(fan.PROVENANCE, proof)
            manifest['files'][fan.PROVENANCE] = digest(self.root / fan.PROVENANCE)
            self.put_json('manifest.json', manifest)
            self.assertFalse(self.valid())
            self.assertFalse(check_legacy(self.root, self.tag, self.commit))
            proof['tag'] = self.tag
            self.put_json(fan.PROVENANCE, proof)
            manifest['files'][fan.PROVENANCE] = digest(self.root / fan.PROVENANCE)
            self.put_json('manifest.json', manifest)
            self.assertTrue(self.valid())
            rel = sorted(fan.OUTPUTS)[0]
            (self.root / rel).unlink()
            manifest['files'].pop(rel)
            self.put_json('manifest.json', manifest)
            self.assertFalse(self.valid())
            self.assertFalse(check_legacy(self.root, self.tag, self.commit))

    def test_historical_pack_verifies_without_a_new_layout(self):
        manifest_path = self.root / 'manifest.json'
        manifest = json.loads(manifest_path.read_text())
        manifest['spec'] = 'gallery-v3'
        self.put_json('manifest.json', manifest)
        self.assertTrue(check_legacy(self.root, self.tag, self.commit))
        self.assertFalse(check_legacy(self.root, self.tag, 'b' * 40))
        sample = next(iter(manifest['files']))
        (self.root / sample).write_bytes(b'changed bytes')
        self.assertFalse(check_legacy(self.root, self.tag, self.commit))
        manifest['files']['../outside.png'] = manifest['files'][sample]
        self.put_json('manifest.json', manifest)
        self.assertFalse(check_legacy(self.root, self.tag, self.commit))
