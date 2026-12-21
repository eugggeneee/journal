import hashlib
import io
import plistlib
import sys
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
    return ({'tag_name': tag, 'draft': False, 'prerelease': False,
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


if __name__ == '__main__':
    unittest.main()
