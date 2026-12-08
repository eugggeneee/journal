"""Проверка контракта IPA для съёмки опубликованного релиза."""
import hashlib
import plistlib
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts/release'))
from ipa_info import BUNDLE_ID, verified_info


class PublishedIpaTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.ipa = Path(temp.name) / 'Journal-v1.2.3.a1-beta.6-ios.ipa'
        info = {'CFBundleIdentifier': BUNDLE_ID, 'CFBundleShortVersionString': '1.2.3',
                'CFBundleVersion': '28', 'MinimumOSVersion': '15.0'}
        with zipfile.ZipFile(self.ipa, 'w') as archive:
            archive.writestr('Payload/Runner.app/Info.plist', plistlib.dumps(info))
        self.release = {'tag_name': 'v1.2.3.a1-beta.6', 'assets': [{
            'name': self.ipa.name, 'size': self.ipa.stat().st_size,
            'digest': 'sha256:' + hashlib.sha256(self.ipa.read_bytes()).hexdigest()}]}

    def test_numeric_version_for_beta_with_icon_revision(self):
        asset, info = verified_info(self.release, self.ipa)
        self.assertEqual(asset['name'], self.ipa.name)
        self.assertEqual(info['CFBundleVersion'], '28')

    def test_rejects_damaged_asset(self):
        self.ipa.write_bytes(self.ipa.read_bytes() + b'x')
        with self.assertRaises(ValueError):
            verified_info(self.release, self.ipa)
