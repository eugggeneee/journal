"""Offline negative cases for the app-only Pixel capture adapter (no emulator required)."""
import importlib.util
import struct
import tempfile
import unittest
from pathlib import Path
import xml.etree.ElementTree as ET
import zlib

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('android_gallery_adapter', ROOT/'scripts/screenshots/android_app.py')
adapter = importlib.util.module_from_spec(spec)
spec.loader.exec_module(adapter)


def chunk(kind, raw):
    return struct.pack('>I', len(raw)) + kind + raw + struct.pack('>I', zlib.crc32(kind + raw))


def tiny(pixels=b'\0\x07\x30\x11'):
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', 1, 1, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(pixels)) + chunk(b'IEND', b''))


class AndroidAppCaptureTests(unittest.TestCase):
    def test_pixel_stream_not_only_signature_or_header(self):
        raw = tiny()
        adapter.check_png(raw, (1, 1))
        for bad in (raw[:-4], raw+b'x', raw[:40]+bytes([raw[40]^4])+raw[41:], tiny(b''), tiny(b'0'*5)):
            with self.subTest(bad=bad[-18:]), self.assertRaises(ValueError):
                adapter.check_png(bad, (1, 1))
        with self.assertRaises(ValueError):
            adapter.check_png(raw, (1080, 2424))

    def test_native_avd_is_not_a_renamed_or_scaled_phone(self):
        ini = 'hw.device.manufacturer = Google\nhw.device.name=pixel_10\n'
        args = [ini, adapter.AVD, adapter.AVD+'\nOK', 'Physical size: 1080x2424', '36', 'google/sdk/emu']
        adapter.parse_device(*args)
        for i, bad in [(0, ini.replace('pixel_10','pixel_7')), (0, ini.replace('Google','Generic')),
                       (1, 'user-physical-phone'), (2,'old-console-name'),
                       (3,'Physical size: 1080x2400\nOverride size: 1080x2424'), (4,'35')]:
            alt = args.copy()
            alt[i] = bad
            with self.subTest(i=i), self.assertRaises(ValueError):
                adapter.parse_device(*alt)

    def test_foreign_window_and_launcher_are_never_valid_app_evidence(self):
        mine = 'mCurrentFocus=Window{102 u0 eugggeneee.journal/.MainActivity}'
        self.assertTrue(adapter.focus_is_journal(mine))
        for bad in ('', 'ActivityRecord{eugggeneee.journal/.MainActivity}',
                    'mCurrentFocus=Window{u0 com.android.launcher/.Launcher}',
                    mine+'\nmCurrentFocus=Window{u0 com.android.systemui/.Panel}',
                    'topResumedActivity=ActivityRecord{u0 not.eugggeneee.journal/.MainActivity}'):
            self.assertFalse(adapter.focus_is_journal(bad))

    def test_network_callback_is_debug_only_and_loopback_only(self):
        with tempfile.TemporaryDirectory() as td:
            app = Path(td); path = app/'android/app/src/debug/AndroidManifest.xml'
            path.parent.mkdir(parents=True)
            path.write_text('<manifest/>')
            adapter.prepare(app)
            adapter.prepare(app)
            self.assertEqual(len(ET.parse(path).findall('application')), 1)
            config = ET.parse(path.parent/'res/xml/journal_app_capture_network.xml')
            self.assertEqual(config.find('base-config').get('cleartextTrafficPermitted'), 'false')
            self.assertEqual([x.text for x in config.findall('.//domain')], ['127.0.0.1'])
            self.assertFalse((app/'android/app/src/main').exists())

    def test_sdk_fallback_profile_is_independent_of_prior_capture_artifacts(self):
        profile = ET.parse(ROOT/'scripts/screenshots/android_app_pixel10.xml')
        self.assertEqual(profile.findtext('.//{*}id'), 'pixel_10')
        self.assertEqual(profile.findtext('.//{*}x-dimension'), '1080')
        self.assertEqual(profile.findtext('.//{*}y-dimension'), '2424')
        flow = (ROOT/'.github/workflows/app-android-screens.yml').read_text()
        self.assertNotIn('screenshots/widgets/', flow)
        self.assertNotIn('workflow_dispatch:', flow)
        self.assertNotIn('contents: write', flow)
