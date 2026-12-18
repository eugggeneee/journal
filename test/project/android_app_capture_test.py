"""Offline negative cases for the app-only Pixel capture adapter (no emulator required)."""
from fractions import Fraction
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

    def test_pixel_display_size_uses_nearest_exact_width_with_unmodified_framebuffer(self):
        # Android DisplayMetrics.density is float32. 2.7 is not exact even
        # though the ideal rational 1080/2.7 is an integer; it can still spill
        # debug sliver geometry. The true stored 2.5 makes 432 exactly.
        def android_dpr(dpi):
            return struct.unpack('>f', struct.pack('>f', dpi/160))[0]

        checked = adapter.display_settings('Physical density: 420\nOverride density: 400')
        self.assertEqual(checked['physicalDensityDpi'], 420)
        self.assertEqual(checked['effectiveDensityDpi'], 400)
        actual = adapter.view_metrics('1080x2424', str(android_dpr(400)))
        self.assertEqual(actual, dict(widthPixels=1080, heightPixels=2424, devicePixelRatio=2.5,
                                    logicalWidthDp=432, logicalHeightDp=969.6))
        self.assertNotEqual(android_dpr(432), 2.7)
        self.assertFalse((1080 / android_dpr(420)).is_integer())
        nearby = [n for n in range(400, 441)
                  if Fraction(160*1080, n).denominator == 1
                  and Fraction.from_float(android_dpr(n)) == Fraction(n, 160)]
        self.assertEqual(nearby, [400])
        for bad in ('Physical density: 420', 'Physical density: 400',
                    'Physical density: 420\nOverride density: 432',
                    'Physical density: 420\nOverride density: 400\nOverride density: 420'):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                adapter.display_settings(bad)
        for wh, dpr in [('1080x2424', str(android_dpr(420))), ('1080x2424', str(android_dpr(432))),
                       ('1079x2424', '2.5'), ('2424x1080', '2.5'), ('1080x2425', '2.5'), (None, '2.5')]:
            with self.subTest(wh=wh, dpr=dpr), self.assertRaises(ValueError):
                adapter.view_metrics(wh, dpr)
        self.assertEqual(adapter.view_metrics('1080x2368', '2.5')['logicalWidthDp'], 432)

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
            harness = app/'integration_test/journal_screens_test.dart'
            harness.parent.mkdir()
            harness.write_text((ROOT/'scripts/screenshots/scenes.dart.in').read_text())
            adapter.prepare(app)
            adapter.prepare(app)
            text = harness.read_text()
            self.assertEqual(text.count('x-journal-native-view'), 1)
            self.assertIn('${nativeView.width.round()}x${nativeView.height.round()}', text)
            self.assertNotIn(chr(92)+'$', text)
            self.assertIn('expect(tester.takeException(), isNull, reason: name);', text)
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
