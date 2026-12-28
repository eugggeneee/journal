import hashlib
import io
import json
import plistlib
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts/release'))
import altstore_feed as feed


def fixture(*, bundle=feed.BUNDLE, version='1.1.0', tag='v1.1.0', sum_override=None, with_widgets=False):
    marker = io.BytesIO()
    with zipfile.ZipFile(marker, 'w') as archive:
        archive.writestr('Payload/Runner.app/Info.plist', plistlib.dumps({
            'CFBundleIdentifier': bundle, 'CFBundleShortVersionString': version,
            'CFBundleVersion': '64', 'MinimumOSVersion': '15.0',
        }))
        if with_widgets:
            archive.writestr('Payload/Runner.app/PlugIns/JournalWidgets.appex/Info.plist', plistlib.dumps({}))
    ipa = marker.getvalue()
    name = f'Journal-{tag}-ios.ipa'
    expected = hashlib.sha256(ipa).hexdigest() if sum_override is None else sum_override
    sums = f'{expected}  {name}\n'.encode()
    def asset(name, payload):
        return {'name': name, 'state': 'uploaded', 'size': len(payload),
                'digest': f'sha256:{hashlib.sha256(payload).hexdigest()}',
                'browser_download_url': f'{feed.RELEASE}/download/{tag}/{name}'}
    return ({'id': 64, 'tag_name': tag, 'draft': False, 'prerelease': False,
             'published_at': '2026-12-11T19:05:14Z',
             'assets': [asset(name, ipa), asset('SHA256SUMS.txt', sums)]}, ipa, sums)


class AltStoreFeedTest(unittest.TestCase):
    def test_inline_checksums_match_github_digest_and_download(self):
        release, ipa, sums = fixture()
        release['assets'].pop()
        release['body'] = 'SHA-256\n```\n' + sums.decode() + '```'
        self.assertTrue(feed.refresh(release, ipa, None)['apps'])
        for body in ('', sums.decode() * 2, '0' * 64 + sums.decode()[64:]):
            release['body'] = body
            with self.assertRaises(ValueError):
                feed.refresh(release, ipa, None)

    def test_widget_permissions(self):
        for present in (True, False):
            app, = feed.refresh(*fixture(with_widgets=present))['apps']
            self.assertEqual(app['appPermissions']['entitlements'],
                             ['com.apple.security.application-groups'] if present else [])

    def test_exact_stable_metadata(self):
        actual = feed.refresh(*fixture())
        self.assertNotIn('website', actual)
        app, = actual['apps']
        self.assertEqual(app['bundleIdentifier'], feed.BUNDLE)
        self.assertEqual(actual['iconURL'], app['iconURL'])
        self.assertEqual(feed.ICON, f'https://raw.githubusercontent.com/{feed.REPO}/main/assets/brand/altstore-icon.png')
        latest, = app['versions']
        self.assertEqual((latest['version'], latest['buildVersion'], latest['minOSVersion']), ('1.1.0', '64', '15.0'))
        self.assertEqual(latest['downloadURL'], f'{feed.RELEASE}/download/v1.1.0/Journal-v1.1.0-ios.ipa')
        self.assertEqual(feed.refresh(*fixture(tag='v1.1.0.a2'))['apps'][0]['versions'][0]['version'], '1.1.0')

    def test_rejects_unexpected_release_and_identity(self):
        for bad in (fixture(bundle='example.other'), fixture(version='9.0.0'), fixture(tag='v1.1.0-beta.3')):
            with self.assertRaises(ValueError):
                feed.refresh(*bad)
        for status in ('draft', 'prerelease'):
            release, ipa, sums = fixture()
            release[status] = True
            with self.assertRaises(ValueError):
                feed.refresh(release, ipa, sums)

    def test_rejects_download_and_checksums_tampering(self):
        release, ipa, sums = fixture()
        for invalid in ((release, ipa+b'bad', sums), (release, ipa, sums+b'bad'), fixture(sum_override='f'*64)):
            with self.assertRaises(ValueError):
                feed.refresh(*invalid)
        release['assets'][0]['browser_download_url'] += '?untrusted=1'
        with self.assertRaises(ValueError):
            feed.refresh(release, ipa, sums)


    def test_release_fingerprint_binds_the_actual_stable_ipa_and_checksum(self):
        release, _, sums = fixture()
        original = feed.release_fingerprint(release)
        self.assertRegex(original, r'^[0-9a-f]{64}$')
        release['assets'][0]['download_count'] = 999
        self.assertEqual(feed.release_fingerprint(release), original)
        release['id'] += 1
        self.assertNotEqual(feed.release_fingerprint(release), original)
        release['id'] -= 1
        release['assets'][1]['digest'] = 'sha256:' + 'f' * 64
        self.assertNotEqual(feed.release_fingerprint(release), original)
        release['assets'].pop()
        release['body'] = 'SHA-256\n```\n' + sums.decode() + '```'
        self.assertNotEqual(feed.release_fingerprint(release), original)
        inline = feed.release_fingerprint(release)
        release['body'] = 'Новая вступительная строка.\n' + sums.decode()
        self.assertEqual(feed.release_fingerprint(release), inline)
        release['body'] += sums.decode()
        with self.assertRaises(ValueError):
            feed.release_fingerprint(release)
        release['body'] = '0' * 64 + sums.decode()[64:]
        with self.assertRaises(ValueError):
            feed.release_fingerprint(release)

    def test_icon_must_be_public_and_identical_before_publishing(self):
        data = b'\x89PNG\r\n\x1a\nfixture'
        with tempfile.TemporaryDirectory() as work:
            icon = Path(work) / 'icon.png'
            icon.write_bytes(data)
            seen = []
            def exact(url, limit):
                seen.append((url, limit))
                return data
            feed.verify_icon(icon, exact)
            self.assertEqual(seen, [(feed.ICON, 2_000_000)])
            with self.assertRaises(ValueError):
                feed.verify_icon(icon, lambda *_: data + b'other')
            icon.write_bytes(b'NotPNG')
            with self.assertRaises(ValueError):
                feed.verify_icon(icon, exact)
            icon.unlink()
            with self.assertRaises(ValueError):
                feed.verify_icon(icon, exact)

    def test_source_contains_only_the_checked_feed_and_preserves_old_on_error(self):
        source = feed.refresh(*fixture())
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            dist = root / 'public'
            target = feed.write_source(dist, source)
            self.assertEqual([p.name for p in dist.iterdir()], ['altstore.json'])
            self.assertEqual(json.loads(target.read_text()), source)
            before = target.read_bytes()
            (dist / 'index.html').write_text('unexpected', encoding='utf-8')
            with self.assertRaises(ValueError):
                feed.write_source(dist, {'different': True})
            self.assertEqual(target.read_bytes(), before)
            (dist / 'index.html').unlink()
            target.unlink()
            other = root / 'other.json'
            other.write_text('leave intact', encoding='utf-8')
            target.symlink_to(other)
            with self.assertRaises(ValueError):
                feed.write_source(dist, source)
            self.assertEqual(other.read_text(), 'leave intact')
            alias = root / 'alias'
            alias.symlink_to(dist, target_is_directory=True)
            with self.assertRaises(ValueError):
                feed.write_source(alias, source)


if __name__ == '__main__':
    unittest.main()
