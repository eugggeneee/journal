import importlib.util
import plistlib
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest.mock import patch


class SimulatorDataLookupTests(unittest.TestCase):
    def test_scoped_identifier_without_simctl(self):
        path = Path(__file__).resolve().parents[2] / 'scripts/widgets/smoke_ios.py'
        spec = importlib.util.spec_from_file_location('widget_smoke_test', path)
        smoke = importlib.util.module_from_spec(spec)
        with patch.dict(sys.modules, {'record': types.SimpleNamespace(create_device=None)}):
            spec.loader.exec_module(smoke)
        target = '79C26D72-C476-4A9F-B9AF-A52BEF4D233E'
        other = 'B6F38201-B322-42A4-A4E8-1375B4D0230C'
        with tempfile.TemporaryDirectory() as home:
            devices = Path(home) / 'Library/Developer/CoreSimulator/Devices'
            def container(device, leaf, app):
                directory = devices / device / 'data/Containers/Data/Application' / leaf
                directory.mkdir(parents=True)
                (directory / '.com.apple.mobile_container_manager.metadata.plist').write_bytes(
                    plistlib.dumps({'MCMMetadataIdentifier': app}))
                return directory
            container(other, 'irrelevant', smoke.APP_ID)
            container(target, 'incorrect-bundle', 'another.app')
            self.assertIsNone(smoke.local_simulator_app_data(target, home=home))
            actual = container(target, 'target-app', smoke.APP_ID)
            self.assertEqual(smoke.local_simulator_app_data(target, home=home), actual)
            container(target, 'ambiguous-duplicate', smoke.APP_ID)
            self.assertIsNone(smoke.local_simulator_app_data(target, home=home))
            with self.assertRaises(ValueError):
                smoke.local_simulator_app_data('../../outside', home=home)


if __name__ == '__main__':
    unittest.main()
