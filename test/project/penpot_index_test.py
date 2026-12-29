import copy
import base64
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


class CurrentPenpotIndexTest(unittest.TestCase):
    def setUp(self):
        # Keep transition tests deterministic after either live channel advances.
        # The production seed is separately anchored by validate(); the legacy
        # entry below is a unit-test fixture, not a publication receipt.
        self.live = index.read_json(ROOT / 'design/penpot/index.json')
        self.old = {
            'schema': 2, 'repository': index.REPO,
            'channels': {'beta': {
                'tag': index.LEGACY_TAG, 'sha256': index.LEGACY_SHA,
                'bytes': 1077868894, 'publication': copy.deepcopy(index.LEGACY_PUBLICATION),
                'notes': 'Исторический тестовый changelog.',
                'storage': copy.deepcopy(index.LEGACY_LOCATOR),
            }, 'stable': None},
            'archive': copy.deepcopy(self.live['archive'][:len(index.SEED_TAGS)]),
        }
        self.data = b'authentic-fixture-bytes'
        self.h = hashlib.sha256(self.data).hexdigest()
        self.candidate = self.make_candidate('v1.1.1', 'stable')

    def make_candidate(self, tag, channel, data=None, asset=8):
        data = self.data if data is None else data
        h = hashlib.sha256(data).hexdigest()
        return {'channel': channel, 'atlas': {
            'tag': tag, 'sha256': h, 'bytes': len(data), 'notes': 'Проверенные изменения.',
            'publication': {'releaseId': 5, 'sourceSha': 'a' * 40, 'capturesSha256': 'b' * 64},
            'storage': {'kind': 'release-asset', 'releaseId': 7, 'assetId': asset,
                        'tag': 'media/penpot/' + h, 'name': h + '.penpot'}}}

    def test_exact_grandfathered_consolidation_transition_only_once(self):
        old=self.old['channels']['beta']
        candidate=self.make_candidate(index.LEGACY_TAG,'beta')
        candidate['atlas']['publication'].update(releaseId=old['publication']['releaseId'],
            sourceSha=old['publication']['sourceSha'])
        candidate['atlas']['notes']=old['notes']
        with self.assertRaisesRegex(ValueError,'Same-version'):index.extend(self.old,candidate)
        updated=index.extend_consolidated(self.old,candidate)
        self.assertEqual(updated['archive'],self.old['archive'])
        index.verify_history(self.old,updated)
        self.assertEqual(index.retirement_plan(self.old,updated)[0]['storage'],index.LEGACY_LOCATOR)
        with self.assertRaisesRegex(ValueError,'once'):index.extend_consolidated(updated,candidate)
        for key,value in [('notes','different'),('tag','v1.1.1-beta.28')]:
            changed=copy.deepcopy(candidate);changed['atlas'][key]=value
            with self.assertRaises(ValueError):index.extend_consolidated(self.old,changed)
        changed=copy.deepcopy(candidate);changed['atlas']['publication']['sourceSha']='f'*40
        with self.assertRaises(ValueError):index.extend_consolidated(self.old,changed)

    def test_seed_and_actual_current_paths(self):
        index.validate(self.live)
        self.assertEqual([e['tag'] for e in self.live['archive'][:len(index.SEED_TAGS)]], index.SEED_TAGS)
        self.assertTrue(all('storage' not in e and e['notes'] for e in self.live['archive']))
        beta = self.live['channels']['beta']
        self.assertIsNotNone(beta)
        self.assertGreaterEqual(index.version(beta['tag']), index.version(index.LEGACY_TAG))
        index.verify_git(self.live, ref='HEAD')

    def test_later_channels_keep_incremental_history(self):
        stable = index.extend(self.old, self.candidate)
        both = index.extend(stable, self.make_candidate('v1.1.1-beta.28', 'beta', b'new beta', asset=9))
        newest = index.extend(both, self.make_candidate('v1.1.2', 'stable', b'new stable', asset=10))
        index.verify_history(self.old, stable)
        index.verify_history(stable, both)
        index.verify_history(both, newest)
        self.assertEqual([e['tag'] for e in newest['archive'][-2:]], [index.LEGACY_TAG, 'v1.1.1'])
        self.assertEqual(newest['channels']['stable']['tag'], 'v1.1.2')
        self.assertEqual(newest['channels']['beta']['tag'], 'v1.1.1-beta.28')

    def test_append_first_stable_and_retry(self):
        new = index.extend(self.old, self.candidate)
        self.assertEqual(new['channels']['stable'], self.candidate['atlas'])
        self.assertEqual(new['channels']['beta'], self.old['channels']['beta'])
        self.assertEqual(new['archive'], self.old['archive'])
        self.assertEqual(index.extend(new, self.candidate), new)
        self.assertIsNone(self.old['channels']['stable'])

    def test_replacement_retains_metadata_only_and_plans_retirement(self):
        new = index.extend(self.old, self.candidate)
        e = self.make_candidate('v1.1.2', 'stable', b'new stable', asset=9)
        result = index.extend(new, e)
        self.assertEqual(result['channels']['stable'], e['atlas'])
        self.assertEqual(result['archive'][:-1], new['archive'])
        self.assertEqual(result['archive'][-1], index.archived(self.candidate['atlas']))
        self.assertNotIn('storage', result['archive'][-1])
        self.assertEqual(index.retirement_plan(new, result)[0]['storage'], self.candidate['atlas']['storage'])
        self.assertEqual(result['channels']['beta'], new['channels']['beta'])
        index.verify_history(new, result)

    def test_still_referenced_payload_not_retired(self):
        new = index.extend(self.old, self.candidate)
        beta = self.make_candidate('v1.1.1-beta.28', 'beta')
        both = index.extend(new, beta)
        later = index.extend(both, self.make_candidate('v1.1.2', 'stable', b'new stable', asset=9))
        self.assertEqual(index.retirement_plan(both, later), [])

    def test_refuse_mutated_history_or_locator(self):
        new = index.extend(self.old, self.candidate)
        for key, value in (('notes', 'changed'), ('bytes', 9)):
            c = copy.deepcopy(self.candidate)
            c['atlas'][key] = value
            with self.assertRaises(ValueError):
                index.extend(new, c)
        c = copy.deepcopy(self.candidate)
        c['atlas']['storage']['assetId'] = 2
        with self.assertRaises(ValueError):
            index.extend(new, c)

    def test_no_new_lfs_unverified_cross_channel_older(self):
        for bad in (
            self.make_candidate('v1.1.1-beta.28', 'stable'),
            self.make_candidate('v1.1.1-beta.26', 'beta'),
        ):
            with self.assertRaises(ValueError):
                index.extend(self.old, bad)
        c = copy.deepcopy(self.candidate)
        c['atlas']['storage'] = {'kind': 'lfs'}
        with self.assertRaises(ValueError):
            index.extend(self.old, c)
        c = copy.deepcopy(self.candidate)
        c['atlas']['publication'] = None
        with self.assertRaises(ValueError):
            index.extend(self.old, c)

    def test_stable_icon_revision(self):
        new = index.extend(self.old, self.candidate)
        e = self.make_candidate('v1.1.1.a1', 'stable')
        updated = index.extend(new, e)
        self.assertEqual(updated['channels']['stable'], e['atlas'])

    def test_history_anchor_and_comparison(self):
        bad = copy.deepcopy(self.old)
        bad['archive'][0]['tag'] = 'v3.4.5-beta.1'
        with self.assertRaises(ValueError):
            index.validate(bad)
        new = index.extend(self.old, self.candidate)
        index.verify_history(self.old, new)
        with self.assertRaises(ValueError):
            index.verify_history(new, self.old)
        bad = copy.deepcopy(new)
        bad['archive'].append(dict(index.archived(self.candidate['atlas']), tag='v1.0.0'))
        with self.assertRaisesRegex(ValueError, 'Archive must contain metadata'):
            index.verify_history(self.old, bad)

    def test_no_historical_locators_duplicate_or_current_removal(self):
        for key, value in (('storage', self.candidate['atlas']['storage']), ('tag', 'v1.1.1-beta.14')):
            bad = copy.deepcopy(self.old)
            bad['archive'][0][key] = value
            with self.assertRaises(ValueError):
                index.validate(bad)
        bad = copy.deepcopy(self.old)
        bad['channels']['beta'] = None
        with self.assertRaises(ValueError):
            index.validate(bad)

    def test_payload_readback_exact_and_no_auth(self):
        obj = self.candidate['atlas']
        s = obj['storage']
        asset = {'id': 8, 'name': s['name'], 'state': 'uploaded', 'size': len(self.data),
                 'digest': 'sha256:' + self.h, 'browser_download_url': index.media_url(s)}
        release = {'id': 7, 'tag_name': s['tag'], 'draft': False, 'published_at': '2026-01-01',
                   'prerelease': True, 'assets': [asset]}
        def opener(request, **_):
            self.assertNotIn('Authorization', request.headers)
            self.assertEqual(request.full_url, index.media_url(s))
            return io.BytesIO(self.data)
        index.verify_public_asset(self.h, obj, api=lambda _: release, opener=opener)
        with self.assertRaises(ValueError):
            index.verify_public_asset(self.h, obj, api=lambda _: release, opener=lambda *a, **k: io.BytesIO(b'corrupt'))
        asset['digest'] = 'sha256:' + 'b' * 64
        with self.assertRaises(ValueError):
            index.verify_public_asset(self.h, obj, api=lambda _: release, opener=opener)

    def test_release_source_binding(self):
        entry = self.candidate['atlas']
        r = {'id': 5, 'tag_name': entry['tag'], 'draft': False, 'published_at': '2026-01-01',
             'prerelease': False, 'assets': [{'name': f'Journal-{entry["tag"]}-{x}', 'state': 'uploaded',
               'size': 1, 'digest': 'sha256:' + 'c' * 64} for x in ('android.apk', 'ios.ipa')]}
        def api(path):
            return r if path.startswith('/releases/') else {'object': {'type': 'commit', 'sha': 'a' * 40}}
        index.verify_public_release(entry, api=api)
        r['draft'] = True
        with self.assertRaises(ValueError):
            index.verify_public_release(entry, api=api)

    def test_only_exact_historical_stable_may_have_legacy_extras(self):
        entry = self.make_candidate('v1.1.0', 'stable')['atlas']
        source = '007c3efcec2b79f11f93aa5964d01253cf65dcfd'
        entry['publication'].update(releaseId=478713749, sourceSha=source)
        assets = [
            dict(name='Journal-v1.1.0-android.apk', state='uploaded', size=62778374,
                 digest='sha256:b8d2bf1a11c9b75cf041890c0eebcbb78b915aaf5a722613dd8f7949251af2c2'),
            dict(name='Journal-v1.1.0-ios.ipa', state='uploaded', size=47409016,
                 digest='sha256:d5f7b293237c4044a42b491f88b7d7633a180809a6d2f9d0fb5c8fb9ed20594e'),
            dict(name='SHA256SUMS', state='uploaded', size=100)]
        r = dict(id=478713749, tag_name='v1.1.0', draft=False, published_at='2026-12-11',
                 prerelease=False, assets=assets)
        def api(path):
            return r if path.startswith('/releases/') else {'object': {'type': 'commit', 'sha': source}}
        index.verify_public_release(entry, api=api)
        assets[0]['size'] += 1
        with self.assertRaisesRegex(ValueError, 'Pinned historical stable'):
            index.verify_public_release(entry, api=api)
        assets[0]['size'] -= 1
        r['id'] = entry['publication']['releaseId'] = 999
        with self.assertRaisesRegex(ValueError, 'Missing or unverifiable'):
            index.verify_public_release(entry, api=api)

    def test_latest_ignores_media_rc_and_draft(self):
        def release(tag, beta, draft=False):
            return dict(tag_name=tag, prerelease=beta, draft=draft, published_at='2026-01-01')
        releases = [release('v1.1.1', False), release('v1.1.1-beta.28', True),
                    release('v2.0.0-beta.1', True, True), release('media/penpot/' + self.h, True),
                    release('v9.0.0-rc.1', True), release('v1.1.0', False)]
        self.assertEqual(index.latest_published('stable', api=lambda p: releases), 'v1.1.1')
        self.assertEqual(index.latest_published('beta', api=lambda p: releases), 'v1.1.1-beta.28')

    def test_capture_binding_and_atomic_cas(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'captures.json'
            entry = self.candidate['atlas']
            cap = {'schema': 'journal-penpot-app-widget-current-v1', 'basePages': 0,
                   'identity': {'source': 'a' * 40, 'tag': entry['tag']}, 'nativeImageCount': 1,
                   'widgetImageCount': 1, 'newPages': 1, 'outputSHA256': self.h, 'outputBytes': entry['bytes'],
                   'widgetStatus': 'verified', 'profileCoverage':['portrait','android','iphone','ipad','pixel','tablet']}
            path.write_text(json.dumps(cap))
            entry['publication']['capturesSha256'] = index.digest(path.read_bytes())
            index.verify_capture_manifest(entry, path)
            cap['basePages'] = 1
            path.write_text(json.dumps(cap))
            entry['publication']['capturesSha256'] = index.digest(path.read_bytes())
            with self.assertRaises(ValueError):
                index.verify_capture_manifest(entry, path)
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

    def test_retirement_predecessor_must_be_public_exact_main_ancestor(self):
        raw = json.dumps(self.old).encode()
        revision, head = 'a' * 40, 'b' * 40
        previous = {'type':'file','encoding':'base64','content':base64.b64encode(raw).decode()}
        compare = dict(status='ahead', merge_base_commit={'sha': revision})
        def api(path):
            if path == '/contents/design/penpot/index.json?ref=' + revision:
                return previous
            if path == '/git/ref/heads/main':
                return {'object': {'type': 'commit', 'sha': head}}
            self.assertEqual(path, '/compare/' + revision + '...' + head)
            return compare
        self.assertEqual(index.verify_previous_public_index(raw, revision, api), self.old)
        with self.assertRaisesRegex(ValueError, 'exact public commit'):
            index.verify_previous_public_index(b'fabricated old', revision, api)
        compare['status'] = 'diverged'
        with self.assertRaisesRegex(ValueError, 'public main ancestor'):
            index.verify_previous_public_index(raw, revision, api)
        with self.assertRaisesRegex(ValueError, 'exact commit'):
            index.verify_previous_public_index(raw, 'main', api)

    def test_retire_verified_only_after_public_current_readback(self):
        old = index.extend(self.old, self.candidate)
        updated = index.extend(old, self.make_candidate('v1.1.2', 'stable', b'new stable', asset=9))
        # Distinct media object/release ID in this synthetic replacement.
        updated['channels']['stable']['storage']['releaseId'] = 99
        raw = json.dumps(updated).encode()
        retired = self.candidate['atlas']
        storage = retired['storage']
        asset = dict(id=storage['assetId'], name=storage['name'], size=retired['bytes'],
                     digest='sha256:' + retired['sha256'], state='uploaded')
        release = dict(id=storage['releaseId'], tag_name=storage['tag'], prerelease=True, draft=False, assets=[asset])
        observed = []
        current_raw = raw
        def api(path):
            if path.startswith('/contents/'):
                return {'type':'file','encoding':'base64','content':base64.b64encode(current_raw).decode()}
            self.assertEqual(path, '/releases/' + str(storage['releaseId']))
            return release
        def delete(assetid):
            observed.append(assetid)
            release['assets'] = []
        with patch.object(index, 'verify_public_release') as verify_release, patch.object(index, 'verify_public_asset', side_effect=ValueError('bad readback')):
            with self.assertRaisesRegex(ValueError, 'bad readback'):
                index.retire_verified(old, updated, raw, api=api, delete=delete)
            self.assertEqual(observed, [])
        with patch.object(index, 'verify_public_release'), patch.object(index, 'verify_public_asset'):
            current_raw = b'stale index'
            with self.assertRaisesRegex(ValueError, 'publicly readable current'):
                index.retire_verified(old, updated, raw, api=api, delete=delete)
            self.assertEqual(observed, [])
            current_raw = raw
            asset['id'] = 999
            with self.assertRaisesRegex(ValueError, 'modified or foreign'):
                index.retire_verified(old, updated, raw, api=api, delete=delete)
            self.assertEqual(observed, [])
            asset['id'] = storage['assetId']
            release['tag_name'] = 'v1.1.0'
            with self.assertRaisesRegex(ValueError, 'non-media release'):
                index.retire_verified(old, updated, raw, api=api, delete=delete)
            self.assertEqual(observed, [])
            release['tag_name'] = storage['tag']
            index.retire_verified(old, updated, raw, api=api, delete=delete)
            self.assertEqual(observed, [storage['assetId']])
            index.retire_verified(old, updated, raw, api=api, delete=delete)
            self.assertEqual(observed, [storage['assetId']])

    def test_cas_saves_verified_proof_without_replacing_old_on_failure(self):
        with tempfile.TemporaryDirectory() as d:
            target = Path(d)/'index.json'
            original = json.dumps(self.old).encode()
            target.write_bytes(original)
            proof = b'fixture verified current proof'
            self.candidate['atlas']['publication']['capturesSha256'] = index.digest(proof)
            updated = index.extend(self.old, self.candidate)
            dest = target.parent/'proofs'/(index.digest(proof)+'.json')
            with patch.object(index.os,'replace',side_effect=OSError('failure before CAS publish')):
                with self.assertRaises(OSError):
                    index.commit_index(target,index.digest(original),updated,proof=proof)
            self.assertEqual(target.read_bytes(),original)
            self.assertFalse(dest.exists())
            index.commit_index(target,index.digest(original),updated,proof=proof)
            self.assertEqual(dest.read_bytes(),proof)
            self.assertEqual(index.read_json(target),updated)

    def test_exact_handoff_source_and_resealed_payload(self):
        import owner_artifact
        entry = self.candidate['atlas']
        cap = {'schema':'journal-penpot-app-widget-current-v1','basePages':0,
               'identity':{'tag':entry['tag'],'source':'a'*40},
               'nativeImageCount':1,'widgetImageCount':1,'newPages':1,
               'widgetStatus':'verified','profileCoverage':['portrait','android','iphone','ipad','pixel','tablet'],
               'outputSHA256':self.h,'outputBytes':len(self.data)}
        payload = json.dumps(cap).encode()
        entry['publication']['capturesSha256'] = index.digest(payload)
        proof = dict(schema='journal-current-penpot-proof-v1',channel='stable',tag=entry['tag'],
                     source='a'*40,recipe='d'*40,run=123,releaseId=5,notes=entry['notes'],
                     atlasSHA256=self.h,atlasBytes=len(self.data),capturesSHA256=index.digest(payload),
                     profiles=cap['profileCoverage'],widgetStatus='verified')
        event = dict(event='workflow_dispatch',head_branch='main',head_sha='d'*40)
        def extract(path, artifact, out, roots, root_files):
            out.mkdir()
            (out/'proof.json').write_text(json.dumps(proof))
            (out/'captures.json').write_bytes(payload)
            (out/'current.penpot').write_bytes(self.data)
        def get(route):
            return {'jobs':[{'name':'Актуальный Penpot','steps':[{'name':'Собрать и независимо сверить текущий Penpot','conclusion':'success'}]}]}
        with patch.object(owner_artifact,'run_receipt',return_value=(event,{})), patch.object(owner_artifact,'extract',side_effect=extract):
            self.assertEqual(index.verify_handoff(entry,'stable',123,Path('fixture.zip'),get=get),payload)
            proof['source']='c'*40
            with self.assertRaisesRegex(ValueError,'differs'):
                index.verify_handoff(entry,'stable',123,Path('fixture.zip'),get=get)
            proof['source']='a'*40
            event['head_branch']='other'
            with self.assertRaisesRegex(ValueError,'trusted main'):
                index.verify_handoff(entry,'stable',123,Path('fixture.zip'),get=get)

    def test_duplicate_keys_reject(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / 'bad.json'
            p.write_text('{"a": 1, "a": 2}')
            with self.assertRaises(ValueError):
                index.read_json(p)


if __name__ == '__main__':
    unittest.main()
