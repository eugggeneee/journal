"""Current-only builder regression: synthetic PNG fixtures, never native evidence."""
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/project'))
import penpot_current_builder as builder
import penpot_current as current
import penpot_current_integration_test as fixtures


class CurrentAtlasTest(unittest.TestCase):
    def setUp(self):
        self.fixture = fixtures.CurrentAtlasIntegrationTest()
        self.fixture.setUp()
        self.addCleanup(self.fixture.doCleanups)
        self.out = self.fixture.root / 'fresh-out'
        self.out.mkdir()
        self.base = self.fixture.clean_base
        self.base_sha = self.fixture.clean_sha

    def build(self):
        f = self.fixture
        profiles = builder.PROFILES
        identity = dict(f.identity)
        captures = {p: f.captures[p] for p in profiles}
        receipts = {p: f.app_proofs[p] for p in profiles}
        m = builder.build_current(self.base, self.out/'current.penpot', self.out/'captures.json', captures, receipts,
                           identity, expected_sha=self.base_sha,
                           expected_tag=identity['tag'], expected_source=identity['source'],
                            profiles=profiles)
        evidence = (captures, receipts)
        self.assertEqual(current.independently_verify(self.base, self.base_sha, self.out, identity, profiles, evidence), m)
        return m, identity, profiles, evidence

    def test_exact_fresh_beta_has_no_old_pages_and_all_originals(self):
        m, *_ = self.build()
        self.assertEqual(m['basePages'], 0)
        self.assertEqual(m['newPages'], 17)
        self.assertEqual(m['nativeImageCount'], 40)
        self.assertEqual(m['schema'], 'journal-penpot-app-current-v2')
        with zipfile.ZipFile(self.out/'current.penpot') as z:
            self.assertNotIn('objects/archive.bin', z.namelist())
            self.assertEqual(sum('/pages/' in n and n.count('/') == 3 for n in z.namelist()), 17)

    def test_identical_released_inputs_produce_identical_atlas_and_manifest(self):
        # Synthetic fixtures only. Two replay times, unchanged published release
        # and identical PNG evidence. Neither local clock may enter media records.
        from datetime import datetime, timezone

        class Clock(datetime):
            day = 1

            @classmethod
            def now(cls, tz=None):
                return datetime(2032, 1, cls.day, tzinfo=timezone.utc)

        self.fixture.identity["releasePublishedAt"] = "2026-12-30T01:02:03Z"
        with patch.object(builder, "datetime", Clock):
            self.build()
            atlas = (self.out / 'current.penpot').read_bytes()
            captures = (self.out / 'captures.json').read_bytes()
            self.out = self.fixture.root / "replay"
            self.out.mkdir()
            Clock.day = 2
            self.build()
        self.assertEqual(builder.digest(self.out / 'current.penpot'),
                         hashlib.sha256(atlas).hexdigest())
        self.assertTrue(atlas == (self.out / 'current.penpot').read_bytes())
        self.assertTrue(captures == (self.out / 'captures.json').read_bytes())
        with zipfile.ZipFile(self.out / 'current.penpot') as result:
            stamps = {json.loads(result.read(n))["createdAt"] for n in result.namelist()
                      if "/media/" in n and n.endswith(".json")}
        self.assertEqual(stamps, {"2026-12-30T01:02:03Z"})

    def test_publication_stamp_requires_the_actual_published_release(self):
        meta = dict(tag="v1.1.1-beta.99", channel="beta", release_id=42)
        release = dict(id=42, tag_name=meta["tag"], draft=False, prerelease=True, published_at="2026-12-30T01:02:03Z")
        self.assertEqual(current.publication_stamp(meta, release), release["published_at"])
        for update in ({"id": 43}, {"tag_name": "v1.1.1"}, {"draft": True}, {"prerelease": False},
                       {"published_at": None}, {"published_at": "2026-02-31T12:00:00Z"},
                       {"published_at": "2026-12-31T01:00:00"}):
            with self.subTest(update=update), self.assertRaises(ValueError):
                current.publication_stamp(meta, release | update)

    def test_verified_beta_cannot_use_partial_app_profiles(self):
        f=self.fixture;profiles=builder.PROFILES[:2]
        with self.assertRaisesRegex(ValueError,'All six native app profiles'):
            builder.build_current(self.base,self.out/'current.penpot',self.out/'captures.json',
                {p:f.captures[p] for p in profiles},{p:f.app_proofs[p] for p in profiles},f.identity,
                expected_sha=self.base_sha,
                expected_tag=f.identity['tag'],expected_source=f.identity['source'],profiles=profiles)

    def test_source_layout_must_be_committed_at_the_exact_release(self):
        import subprocess
        repo = self.fixture.root / "source"
        repo.mkdir()
        def vcs(*args):
            return subprocess.check_output(["git", "-C", str(repo), *args], text=True).strip()
        vcs("init", "--quiet")
        vcs("config", "user.email", "test@example.invalid")
        vcs("config", "user.name", "Fixture")
        wide = repo / "scripts/screenshots/landscape-layout.txt"
        wide.parent.mkdir(parents=True)
        wide.write_bytes(b"landscape-v1\n")
        vcs("add", "scripts")
        vcs("commit", "--quiet", "-m", "Original layout")
        marker = repo / "scripts/project/penpot-layout.txt"
        marker.parent.mkdir(parents=True)
        marker.write_bytes(b"app-current-v2\n")
        with self.assertRaisesRegex(ValueError, "Unsupported release layout"):
            current.source_policy(repo, vcs("rev-parse","HEAD"))
        vcs("add", "scripts")
        vcs("commit", "--quiet", "-m", "Current layout")
        self.assertEqual(current.source_policy(repo, vcs("rev-parse","HEAD")), builder.PROFILES)
        marker.write_bytes(b"other\n")
        with self.assertRaisesRegex(ValueError, "modified"):
            current.source_policy(repo, vcs("rev-parse","HEAD"))

    def test_fresh_must_not_include_historical_archive(self):
        f = self.fixture
        with self.assertRaisesRegex(ValueError, 'cannot carry historical pages'):
            builder.build_current(f.base, self.out/'current.penpot', self.out/'captures.json', f.captures, f.app_proofs,
                           f.identity, expected_sha=f.base_sha, expected_tag=f.identity["tag"],expected_source=f.identity["source"])

    def test_zero_page_template_with_hidden_payload_is_rejected(self):
        f=self.fixture
        with zipfile.ZipFile(self.base,'a') as z:
            z.writestr('objects/archive.bin',b'old bytes')
        sha=builder.digest(self.base)
        with self.assertRaisesRegex(ValueError,'cannot carry historical pages, media or objects'):
            builder.build_current(self.base,self.out/'current.penpot',self.out/'captures.json',f.captures,f.app_proofs,
               f.identity,expected_sha=sha,
               expected_tag=f.identity['tag'],expected_source=f.identity['source'])
        self.assertFalse((self.out/'current.penpot').exists())

    def test_zero_page_template_with_hidden_metadata_is_rejected(self):
        f=self.fixture
        other=self.fixture.root/'changed-format.penpot'
        with zipfile.ZipFile(self.base) as src,zipfile.ZipFile(other,'w') as dst:
            for n in src.namelist():
                raw=src.read(n)
                if n!='manifest.json':
                    v=json.loads(raw);v['archivedComponents']=['old'];raw=json.dumps(v).encode()
                dst.writestr(n,raw)
        with self.assertRaisesRegex(ValueError,'template metadata differs'):
            builder.build_current(other,self.out/'current.penpot',self.out/'captures.json',f.captures,f.app_proofs,
                f.identity,expected_sha=builder.digest(other),
                expected_tag=f.identity['tag'],expected_source=f.identity['source'])
        self.assertFalse((self.out/'current.penpot').exists())

    def test_nonlatest_published_penpot_build_stops_before_output(self):
        from types import SimpleNamespace
        output=self.fixture.root/'stale-out'
        args=SimpleNamespace(out=output,recipe_root=self.fixture.root,recipe='a'*40,app=self.fixture.root,
                             tag='v1.1.1-beta.98',source='d'*40,channel='beta')
        with patch.dict('os.environ',{'GITHUB_REPOSITORY':current.REPO}), \
             patch.object(current,'git_head'), patch.object(current,'source_policy',return_value=builder.PROFILES), \
             patch.object(current,'identify',return_value={}), patch.object(current,'latest_published',return_value='v1.1.1-beta.99'):
            with self.assertRaisesRegex(ValueError,'older published'):
                current.run(args)
        self.assertFalse(output.exists())

    def test_independent_verify_rejects_resealed_manifest_mismatch(self):
        m, identity, profiles, evidence = self.build()
        m['images'][0]['sha256'] = 'a' * 64
        (self.out/'captures.json').write_text(json.dumps(m))
        with self.assertRaisesRegex(ValueError, 'altering original PNG identity'):
            current.independently_verify(self.base, self.base_sha, self.out, identity, profiles, evidence)

    def test_release_dispatch_and_readonly_exact_gallery_job(self):
        text = (ROOT/'.github/workflows/release.yml').read_text()
        self.assertIn('if [[ "$TAG" == *-beta.* ]]; then channel=beta; fi', text)
        self.assertIn('-f penpot=true', text)
        text = (ROOT/'.github/workflows/screenshots.yml').read_text().split('  penpot_current:',1)[1]
        self.assertIn("github.event_name == 'workflow_dispatch'", text)
        self.assertIn("github.ref == 'refs/heads/main'", text)
        self.assertIn('needs.plan.outputs.candidate == \'false\'', text)
        self.assertIn('contents: read', text)
        self.assertIn('actions: read', text)
        self.assertNotIn('contents: write', text)
        self.assertIn('penpot-current-handoff', text)


if __name__ == '__main__':
    unittest.main()
