"""Generate Android twice; keep ids and the actual click target in sync with native code."""
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / 'scripts/widgets'
A = '{http://schemas.android.com/apk/res/android}'


class AndroidRefreshTest(unittest.TestCase):
    def test_native_install_is_idempotent_and_preserves_receivers(self):
        with patch.object(sys, 'path', [os.fspath(TOOLS), *sys.path]):
            import install
        for gradle_name in ('build.gradle.kts', 'build.gradle'):
            with self.subTest(gradle_name=gradle_name), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                android = root / 'android/app/src/main'
                kotlin = android / 'kotlin/eugggeneee/journal'
                kotlin.mkdir(parents=True)
                (android / "res").mkdir()
                activity = kotlin / 'MainActivity.kt'
                activity.write_text(
                    '''package eugggeneee.journal
class MainActivity {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
    }
}
'''
                )
                (android / 'AndroidManifest.xml').write_text('''<manifest
xmlns:android="http://schemas.android.com/apk/res/android">
<application android:name="${applicationName}"></application></manifest>''')
                gradle = root / 'android/app' / gradle_name
                gradle.write_text('plugins {}\n')
                font = root / 'assets/fonts/JournalTimerDigits-Regular.ttf'
                font.parent.mkdir(parents=True)
                font.write_bytes(b'fake font for the generation-only test')
                roboto = font.with_name('RobotoFlex.ttf')
                roboto.write_bytes(b'body font fixture')

                watched = [activity, gradle, android / 'AndroidManifest.xml', kotlin / 'Widgets.kt',
                           kotlin / 'WidgetRefresh.kt', android / 'res/layout/journal_widget.xml']
                with patch.object(install, 'ROOT', root), patch.object(install, 'resources'):
                    install.android()
                    first = [x.read_bytes() for x in watched]
                    install.android()
                    self.assertEqual(first, [x.read_bytes() for x in watched])
                self.assertEqual((android/'res/font/journal_timer.ttf').read_bytes(), font.read_bytes())
                self.assertEqual((android/'res/font/journal_roboto_flex.ttf').read_bytes(), roboto.read_bytes())

                receivers = {r.attrib[A+'name']: r for r in ET.parse(watched[2]).findall('application/receiver')}
                self.assertEqual(len(receivers), len(install.CARDS)+1)
                self.assertEqual(len(install.CARDS), 21)
                self.assertEqual(receivers['.JournalWidgetRefreshReceiver'].attrib[A+'exported'], 'false')
                package_replaced = receivers['.JournalWidgetRefreshReceiver'].find('intent-filter/action')
                self.assertEqual(package_replaced.attrib[A+'name'], 'android.intent.action.MY_PACKAGE_REPLACED')
                self.assertEqual(gradle.read_text().count('androidx.work:work-runtime:2.11.2'), 1)
                active = {p.stem.removeprefix("journal_") for p in (android/"res/xml").glob("journal_*.xml")
                          if ET.parse(p).getroot().get(A+"widgetFeatures") != "2"}
                self.assertEqual(active, {"day","countdown","tomorrow","tasks"})
                self.assertEqual(active, set(install.CATALOG))
                swift = install.widget_source("")
                self.assertEqual(swift.count("CardWidget(key:"),4)
                catalog_labels = {node.attrib['name']: node.text for node in
                                  ET.parse(android/'res/values/journal_widget_catalog.xml').getroot()}
                for key in active:
                    provider = ET.parse(android/f'res/xml/journal_{key}.xml').getroot()
                    resource = provider.attrib[A+'description'].removeprefix('@string/')
                    self.assertEqual(catalog_labels[resource], install.CATALOG_HELP[key])
                    self.assertNotEqual(catalog_labels[resource], install.CATALOG[key])
                    self.assertIn(f'galleryDescription: "{install.CATALOG_HELP[key]}"', swift)
                    self.assertIn(f'CardWidget(key: "{key}"',swift)
                keys = [x.attrib[A+'widgetCategory'] for x in
                        (ET.parse(p).getroot() for p in (android/'res/xml').glob('journal_*.xml'))]
                self.assertEqual(keys.count('3'), 7)
                self.assertEqual(keys.count('9'), 14)
                node = next(x for x in ET.parse(watched[5]).iter() if x.get(A+'id') == '@+id/refresh_target')
                for dimension in ('layout_width', 'layout_height'):
                    self.assertEqual(node.attrib[A+dimension], '48dp')
                self.assertTrue((android/'res/drawable/journal_refresh_tone.xml').is_file())
                self.assertEqual(node.find('ProgressBar').get(A+'indeterminate'), 'true')
                generated = watched[3].read_text()
                self.assertIn('if(!visible && check!=null) check else openCard()', generated)
                self.assertIn('setOnClickPendingIntent(R.id.refresh_target,check)', generated)
                self.assertIn('val refresh=!locked && key in refreshKeys', generated)
                handler = watched[4].read_text()
                self.assertIn('PendingIntent.getBroadcast', handler)
                self.assertNotIn('PendingIntent.getActivity', handler)
                self.assertNotIn('startActivity(', handler)
                self.assertIn('BackgroundWorker::class.java', handler)
                self.assertIn('ExistingWorkPolicy.KEEP', handler)
                self.assertIn('EXTRA_APPWIDGET_ID', handler)
                self.assertIn('host != home && host != 0', handler)
                self.assertIn('state.requestId != requestId', handler)


if __name__ == '__main__':
    unittest.main()
