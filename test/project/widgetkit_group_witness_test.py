import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[2] / 'scripts/widgets'
sys.path.insert(0, str(SCRIPTS))
from smoke_ios import SNAPSHOT, verify_location


class AppGroupWitnessTest(unittest.TestCase):
    def test_exact_device_group_only(self):
        uid = '5D880F79-DB03-4790-9E9B-1006E2F856DD'
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            data = root/'device/data/Containers/Data/Application'/uid
            native = root/'device/data/Containers/Shared/AppGroup'/uid/SNAPSHOT
            translated = '/private/var/mobile/Containers/Shared/AppGroup/' + uid + '/' + SNAPSHOT
            self.assertEqual(verify_location(data, str(native)), native)
            self.assertEqual(verify_location(data, translated), native)
            with self.assertRaisesRegex(ValueError, 'shared AppGroup'):
                verify_location(data, str(data/SNAPSHOT))
            with self.assertRaisesRegex(ValueError, 'another Simulator'):
                verify_location(data, str(root/'other/data/Containers/Shared/AppGroup'/uid/SNAPSHOT))
            with self.assertRaises(ValueError):
                verify_location(data, None)
            with self.assertRaises(ValueError):
                verify_location(data, str(native.with_name('some-other-file.json')))

    def test_shared_group_symlink_cannot_escape(self):
        uid = '5D880F79-DB03-4790-9E9B-1006E2F856DD'
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            data = root/'device/data/Containers/Data/Application'/uid
            parent = root/'device/data/Containers/Shared/AppGroup'
            parent.mkdir(parents=True)
            (parent/uid).symlink_to(root)
            with self.assertRaisesRegex(ValueError, 'escaped'):
                verify_location(data, '/var/mobile/Containers/Shared/AppGroup/' + uid + '/' + SNAPSHOT)
