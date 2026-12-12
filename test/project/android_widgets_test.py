"""Contract checks for generating Journal's Android widgets from clean Flutter scaffolding."""
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path
import tempfile
import unittest
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
SPEC = spec_from_file_location('setup_android_widgets', ROOT / 'scripts/widgets/android/setup.py')
SETUP = module_from_spec(SPEC)
SPEC.loader.exec_module(SETUP)
A = '{' + SETUP.NS + '}'


class AndroidWidgetsTest(unittest.TestCase):
    def test_widget_generator_idempotent_and_keyguard_opted_in_only_for_safe_families(self):
        with tempfile.TemporaryDirectory() as work:
            native = Path(work)
            manifest = native / 'AndroidManifest.xml'
            manifest.write_text(f'<manifest xmlns:android="{SETUP.NS}"><application /></manifest>'
                                .replace('<application />', '<application></application>'), encoding='utf-8')
            SETUP.install(native, 'eugggeneee.journal')
            first = manifest.read_bytes()
            SETUP.install(native, 'eugggeneee.journal')
            self.assertEqual(first, manifest.read_bytes())
            xml = ET.fromstring(first)
            self.assertEqual(len(xml.findall('uses-permission')), 1)
            app = xml.find('application')
            entries = app.findall('receiver')
            self.assertEqual(len(entries), 19)
            modern = list((native / 'res/xml-v31').glob('jw_*.xml'))
            self.assertEqual(len(modern), 18)
            for meta in modern:
                provider = ET.parse(meta).getroot()
                category = provider.get(A + 'widgetCategory')
                lock = meta.stem.startswith('jw_lock_')
                self.assertEqual(category, 'home_screen|keyguard' if lock else 'home_screen|not_keyguard')
                self.assertEqual(provider.get(A + 'minResizeWidth'), '94dp' if lock else '52dp')
                self.assertEqual(provider.get(A + 'minResizeHeight'), '68dp' if lock else '52dp')
            for entry in entries:
                self.assertEqual(entry.get(A + 'exported'), 'false')
                self.assertNotIn(chr(92), entry.get(A + 'name'))
            files = list((native / 'java/eugggeneee/journal/widgets').glob('*.java'))
            self.assertEqual(len(files), 2)
