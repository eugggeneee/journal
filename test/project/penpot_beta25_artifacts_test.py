"""Synthetic negative/positive tests for the pinned widget archive transfer."""
import hashlib
import json
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import warnings
import zipfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts' / 'project'))
import penpot_beta25_artifacts as artifacts


class WidgetArtifactTransferTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.zips = {}
        self.proofs = {}
        for device in artifacts.DEVICES:
            path = self.make_zip(device, entries=[(f'{device}/manifest.json', '{}'),
                                                   (f'{device}/capture.png', b'not real native proof')])
            self.zips[device] = path
            name = (f'widget-v2-ios-render-{device}-{artifacts.RUN}' if device in ('iPhone', 'iPad')
                    else f'widget-v2-android-{device}-{artifacts.RUN}')
            self.proofs[device] = dict(id=artifacts.IDS[device], name=name,
                digest='sha256:' + hashlib.sha256(path.read_bytes()).hexdigest(),
                size=path.stat().st_size, run=artifacts.RUN, jobId=1)
        self.output = self.root / 'extracted'

    def make_zip(self, name, entries):
        target = self.root / (name + '.zip')
        with zipfile.ZipFile(target, 'w') as archive:
            for filename, content in entries:
                archive.writestr(filename, content)
        return target

    def write_plan(self):
        path = self.root / 'plan.json'
        path.write_text(json.dumps({'widgetArtifacts': self.proofs}))
        return path

    def fake_download(self, args, *, stdout, check):
        self.assertTrue(check)
        self.assertEqual(args[:4], ['gh', 'api', '--method', 'GET'])
        device = next(device for device, entry in self.proofs.items()
                      if args[4] == f'repos/{artifacts.REPO}/actions/artifacts/{entry["id"]}/zip')
        stdout.write(self.zips[device].read_bytes())

    def test_exact_four_verified_transfers(self):
        with patch.object(artifacts.subprocess, 'run', side_effect=self.fake_download) as mock:
            artifacts.download_and_extract(self.write_plan(), self.output, artifacts.REPO)
        self.assertEqual(mock.call_count, 4)
        self.assertEqual({p.name for p in self.output.iterdir()}, set(artifacts.DEVICES))
        for device in artifacts.DEVICES:
            self.assertTrue((self.output / device / 'manifest.json').is_file())
            self.assertEqual((self.output / device / 'capture.png').read_bytes(), b'not real native proof')

    def test_mismatch_prevents_final_output(self):
        self.proofs['pixel_tablet']['digest'] = 'sha256:' + '0' * 64
        with patch.object(artifacts.subprocess, 'run', side_effect=self.fake_download):
            with self.assertRaisesRegex(ValueError, 'digest mismatch'):
                artifacts.download_and_extract(self.write_plan(), self.output, artifacts.REPO)
        self.assertFalse(self.output.exists())
        self.assertFalse(any(self.root.glob('widget-artifacts-*')))

    def test_artifact_receipts_reject_swapped_id_and_partial_name(self):
        self.proofs['iPad']['id'] = self.proofs['iPhone']['id']
        with self.assertRaisesRegex(ValueError, 'Invalid exact widget receipt'):
            artifacts.receipts({'widgetArtifacts': self.proofs})
        self.proofs['iPad']['id'] = artifacts.IDS['iPad']
        self.proofs['iPad']['name'] = self.proofs['iPad']['name'].replace('render', 'partial')
        with self.assertRaisesRegex(ValueError, 'Invalid exact widget receipt'):
            artifacts.receipts({'widgetArtifacts': self.proofs})

    def test_receipt_requires_complete_set(self):
        del self.proofs['iPhone']
        with self.assertRaisesRegex(ValueError, 'Four exact widget'):
            artifacts.receipts({'widgetArtifacts': self.proofs})

    def test_size_and_digest_mismatch_rejected(self):
        path = self.zips['iPhone']
        receipt = self.proofs['iPhone'].copy()
        receipt['size'] += 1
        with self.assertRaisesRegex(ValueError, 'size mismatch'):
            artifacts.check_zip(path, receipt)
        receipt['size'] -= 1
        receipt['digest'] = 'sha256:' + '0' * 64
        with self.assertRaisesRegex(ValueError, 'digest mismatch'):
            artifacts.check_zip(path, receipt)

    def test_reject_unsafe_paths(self):
        for member in ('../escape', 'iPhone/../escape', '/iPhone/outside', 'iPhone\\outside',
                       'iPhone//double', 'evidence/iPhone/unexpected', 'iPad/wrong', 'iPhone/dot/./name'):
            with self.subTest(member=member):
                archive = self.make_zip('unsafe', [('iPhone/manifest.json', '{}'), (member, 'bad')])
                self.output.mkdir(exist_ok=True)
                with self.assertRaisesRegex(ValueError, 'Unsafe widget ZIP member'):
                    artifacts.extract_device(archive, self.output, 'iPhone')
                self.assertFalse((self.output / 'iPhone').exists())

    def test_reject_symlink_and_duplicate(self):
        symlink = zipfile.ZipInfo('iPhone/link')
        symlink.create_system = 3
        symlink.external_attr = (stat.S_IFLNK | 0o777) << 16
        archive = self.make_zip('link', [('iPhone/manifest.json', '{}'), (symlink, '../outside')])
        self.output.mkdir()
        with self.assertRaisesRegex(ValueError, 'Unsafe widget ZIP member'):
            artifacts.extract_device(archive, self.output, 'iPhone')
        with warnings.catch_warnings():
            warnings.simplefilter('ignore', UserWarning)
            archive = self.make_zip('duplicate', [('iPhone/manifest.json', '{}'), ('iPhone/manifest.json', '{}')])
        with self.assertRaisesRegex(ValueError, 'Duplicate widget ZIP member'):
            artifacts.extract_device(archive, self.output, 'iPhone')

    def test_reject_missing_manifest_and_large_payload(self):
        self.output.mkdir()
        archive = self.make_zip('missing', [('iPhone/image.png', 'x')])
        with self.assertRaisesRegex(ValueError, 'Missing device manifest'):
            artifacts.extract_device(archive, self.output, 'iPhone')
        with patch.object(artifacts, 'MAX_BYTES', 1):
            with self.assertRaisesRegex(ValueError, 'Invalid artifact ZIP footprint'):
                artifacts.extract_device(self.zips['iPhone'], self.output, 'iPhone')

    def test_failed_network_leaves_no_output(self):
        with patch.object(artifacts.subprocess, 'run', side_effect=subprocess.CalledProcessError(1, 'gh api')):
            with self.assertRaises(subprocess.CalledProcessError):
                artifacts.download_and_extract(self.write_plan(), self.output, artifacts.REPO)
        self.assertFalse(self.output.exists())


if __name__ == '__main__':
    unittest.main()
