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

    def build(self, legacy=False):
        f = self.fixture
        profiles = builder.PROFILES[:2] if legacy else builder.PROFILES
        identity = dict(f.identity)
        if legacy:
            identity.update(tag=current.LEGACY_STABLE[0], source=current.LEGACY_STABLE[1])
        mode = 'not-present-at-released-source' if legacy else 'verified'
        captures = {p: f.captures[p] for p in profiles}
        receipts = {p: f.app_proofs[p] for p in profiles}
        widgets, wp = ([], {}) if legacy else (f.widget_rows, f.widget_proofs)
        m = builder.build_current(self.base, self.out/'current.penpot', self.out/'captures.json', captures, receipts,
                           identity, widget_rows=widgets, widget_receipts=wp, expected_sha=self.base_sha,
                           expected_tag=identity['tag'], expected_source=identity['source'],
                            profiles=profiles, widget_status=mode)
        evidence = (captures, receipts, widgets, wp)
        self.assertEqual(current.independently_verify(self.base, self.base_sha, self.out, identity, profiles, mode, evidence), m)
        return m, identity, profiles, mode, evidence

    def test_exact_fresh_beta_has_no_old_pages_and_all_originals(self):
        m, *_ = self.build()
        self.assertEqual(m['basePages'], 0)
        self.assertEqual(m['newPages'], 19)
        self.assertEqual(m['nativeImageCount'], 40)
        self.assertGreater(m['widgetImageCount'], 0)
        self.assertEqual(m['widgetStatus'], 'verified')
        self.assertEqual(m['schema'], 'journal-penpot-app-widget-current-v1')
        with zipfile.ZipFile(self.out/'current.penpot') as z:
            self.assertNotIn('objects/archive.bin', z.namelist())
            self.assertEqual(sum('/pages/' in n and n.count('/') == 3 for n in z.namelist()), 19)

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

    def test_pinned_stable_has_only_actual_profile_inventory(self):
        m, *_ = self.build(legacy=True)
        self.assertEqual(m['newPages'], 13)
        self.assertEqual(m['nativeImageCount'], 24)
        self.assertEqual(m['widgetImageCount'], 0)
        self.assertEqual(m['profileCoverage'], ['portrait','android'])
        self.assertEqual(m['widgetStatus'], 'not-present-at-released-source')
        self.assertFalse(any(r['profile'].startswith('widget') for r in m['pages']))

    def test_cannot_pass_new_version_as_no_widget_source(self):
        f = self.fixture
        captures = {p: f.captures[p] for p in builder.PROFILES[:2]}
        receipts = {p: f.app_proofs[p] for p in builder.PROFILES[:2]}
        with self.assertRaisesRegex(ValueError, 'only to exact stable'):
            builder.build_current(self.base, self.out/'current.penpot', self.out/'captures.json', captures, receipts,
                           f.identity, widget_rows=[], widget_receipts={}, expected_sha=self.base_sha,
                           expected_tag=f.identity["tag"],expected_source=f.identity["source"],profiles=builder.PROFILES[:2], widget_status='not-present-at-released-source')

    def test_verified_beta_cannot_use_partial_app_profiles(self):
        f=self.fixture;profiles=builder.PROFILES[:2]
        with self.assertRaisesRegex(ValueError,'all six native app profiles'):
            builder.build_current(self.base,self.out/'current.penpot',self.out/'captures.json',
                {p:f.captures[p] for p in profiles},{p:f.app_proofs[p] for p in profiles},f.identity,
                widget_rows=f.widget_rows,widget_receipts=f.widget_proofs,expected_sha=self.base_sha,
                expected_tag=f.identity['tag'],expected_source=f.identity['source'],profiles=profiles)
    def test_fresh_must_not_include_historical_archive(self):
        f = self.fixture
        with self.assertRaisesRegex(ValueError, 'cannot carry historical pages'):
            builder.build_current(f.base, self.out/'current.penpot', self.out/'captures.json', f.captures, f.app_proofs,
                           f.identity, widget_rows=f.widget_rows, widget_receipts=f.widget_proofs,
                           expected_sha=f.base_sha, expected_tag=f.identity["tag"],expected_source=f.identity["source"])

    def test_zero_page_template_with_hidden_payload_is_rejected(self):
        f=self.fixture
        with zipfile.ZipFile(self.base,'a') as z:
            z.writestr('objects/archive.bin',b'old bytes')
        sha=builder.digest(self.base)
        with self.assertRaisesRegex(ValueError,'cannot carry historical pages, media or objects'):
            builder.build_current(self.base,self.out/'current.penpot',self.out/'captures.json',f.captures,f.app_proofs,
               f.identity,widget_rows=f.widget_rows,widget_receipts=f.widget_proofs,expected_sha=sha,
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
                f.identity,widget_rows=f.widget_rows,widget_receipts=f.widget_proofs,expected_sha=builder.digest(other),
                expected_tag=f.identity['tag'],expected_source=f.identity['source'])
        self.assertFalse((self.out/'current.penpot').exists())

    def test_nonlatest_published_penpot_build_stops_before_output(self):
        from types import SimpleNamespace
        output=self.fixture.root/'stale-out'
        args=SimpleNamespace(out=output,recipe_root=self.fixture.root,recipe='a'*40,app=self.fixture.root,
                             tag='v1.1.1-beta.98',source='d'*40,channel='beta')
        with patch.dict('os.environ',{'GITHUB_REPOSITORY':current.REPO}), \
             patch.object(current,'git_head'), patch.object(current,'source_policy',return_value=(builder.PROFILES,'verified')), \
             patch.object(current,'identify',return_value={}), patch.object(current,'latest_published',return_value='v1.1.1-beta.99'):
            with self.assertRaisesRegex(ValueError,'older published'):
                current.run(args)
        self.assertFalse(output.exists())

    def test_nonlatest_beta27_consolidation_stops_before_raw_inputs(self):
        import penpot_motif_supplement as supplement
        out=self.fixture.root/'stale-consolidated'
        with patch.object(supplement,'latest_published',return_value='v1.1.1-beta.28'), \
             patch.object(supplement,'checked_base') as checked:
            with self.assertRaisesRegex(ValueError,'historical beta.27'):
                supplement.build({},None,None,None,None,out)
            checked.assert_not_called()
        self.assertFalse(out.exists())

    def test_retired_writer_paths_and_cli_are_not_active(self):
        import subprocess
        for rel in ('scripts/project/penpot.py','scripts/project/append_beta23.py','scripts/project/append_beta25.py',
                    'scripts/project/penpot_beta27_build.py','scripts/project/penpot_owner_handoff.py',
                    '.github/workflows/penpot-beta27.yml','.github/workflows/variations-beta27-penpot.yml'):
            self.assertFalse((ROOT/rel).exists(),rel)
        for rel in ('scripts/project/penpot_beta27.py','scripts/project/penpot_motif_supplement.py'):
            for verb in ('build','verify','append'):
                result=subprocess.run([sys.executable,str(ROOT/rel),verb,'unused'],capture_output=True,text=True)
                self.assertNotEqual(result.returncode,0)
                self.assertIn('invalid choice',result.stderr)
        self.assertFalse(hasattr(builder,'append'))

    def test_independent_verify_rejects_resealed_manifest_mismatch(self):
        m, identity, profiles, mode, evidence = self.build()
        m['images'][0]['sha256'] = 'a' * 64
        (self.out/'captures.json').write_text(json.dumps(m))
        with self.assertRaisesRegex(ValueError, 'altering original PNG identity'):
            current.independently_verify(self.base, self.base_sha, self.out, identity, profiles, mode, evidence)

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
