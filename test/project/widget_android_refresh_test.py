"""Contract checks use clean and over-v1 generation, rather than counting hidden legacy widgets."""
import os
from pathlib import Path
import tempfile
import unittest
import sys
import xml.etree.ElementTree as ET
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2];W=ROOT/'scripts/widgets';A='{http://schemas.android.com/apk/res/android}'
class AndroidWidgetsV2Test(unittest.TestCase):
    def test_clean_and_upgrade_have_exactly_the_seven_new_providers(self):
        with patch.object(sys,'path',[os.fspath(W),*sys.path]):
            import install
            import android_v2
        for gradle_name in ('build.gradle','build.gradle.kts'):
            with self.subTest(gradle_name),tempfile.TemporaryDirectory() as t:
                project=Path(t);root=project/'android/app/src/main';k=root/'kotlin/eugggeneee/journal';k.mkdir(parents=True)
                (root/'res/xml').mkdir(parents=True);(root/'res/xml/app_file_paths.xml').write_text('<paths/>')
                (root/'res/xml/journal_now.xml').write_text('<old/>')
                (root/'AndroidManifest.xml').write_text('<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application android:name="${applicationName}"><receiver android:name=".Unrelated"/><!-- JournalWidgets --><receiver android:name=".JournalNow"/><!-- /JournalWidgets --></application></manifest>')
                main=k/'MainActivity.kt';main.write_text('class MainActivity {\n    override fun configureFlutterEngine(flutterEngine: FlutterEngine){\n        super.configureFlutterEngine(flutterEngine)\n    }\n}')
                (root.parent.parent/gradle_name).write_text('plugins{}')
                fonts=project/'assets/fonts';fonts.mkdir(parents=True);(fonts/'JournalTimerDigits-Regular.ttf').write_bytes(b'timer');(fonts/'RobotoFlex.ttf').write_bytes(b'body')
                with patch.object(install,'ROOT',project):
                    install.android()
                    first={str(p.relative_to(root)):p.read_bytes() for p in root.rglob('*') if p.is_file()}
                    install.android()
                    self.assertEqual(first,{str(p.relative_to(root)):p.read_bytes() for p in root.rglob('*') if p.is_file()})
                self.assertTrue((root/'res/xml/app_file_paths.xml').is_file());self.assertFalse(list((root/'res/xml').glob('journal_*.xml')))
                manifest=ET.parse(root/'AndroidManifest.xml');rs=manifest.findall('application/receiver')
                self.assertTrue(any(r.get(A+'name')=='.Unrelated' for r in rs))
                providers={r.get(A+'name'):r.find('meta-data').get(A+'resource').split('/')[-1] for r in rs if r.find('meta-data') is not None}
                self.assertEqual(set(providers),{'.JournalV2'+s.capitalize() for s in ('now','schedule','tasks','grades','absences','week','actions')})
                for cls,file in providers.items():
                    info=ET.parse(root/f'res/xml/{file}.xml').getroot()
                    self.assertEqual(info.get(A+'configure'),'eugggeneee.journal.JournalWidgetConfigureV2')
                    self.assertEqual(info.get(A+'resizeMode'),'horizontal|vertical')
                    self.assertIn('reconfigurable',info.get(A+'widgetFeatures'))
                    self.assertTrue((root/'java/eugggeneee/journal'/(cls[1:]+'.java')).is_file())
                    self.assertEqual(info.get(A+'widgetCategory'),'home_screen|keyguard')
                    for attr in ('previewLayout','previewImage','initialLayout'):
                        folder,name=info.get(A+attr)[1:].split('/')
                        self.assertTrue((root/'res'/folder/(name+'.xml')).is_file())
                for folder in ('values','values-v31'):
                    self.assertTrue((root/f'res/{folder}/v2_widget_dims.xml').is_file())
                self.assertEqual((root.parent.parent/gradle_name).read_text().count('androidx.work:work-runtime:'),1)
                self.assertFalse((k/'WidgetRefresh.kt').exists());self.assertTrue((k/'WidgetRefreshV2.kt').exists())
                self.assertTrue((root/'res/font/journal_timer.ttf').is_file())
                bridge=(k/'Widgets.kt').read_text();self.assertIn('JournalWidgetStoreV2.accept',bridge)
                refresh=(k/'WidgetRefreshV2.kt').read_text();self.assertIn('ExistingWorkPolicy.KEEP',refresh)
                self.assertIn('eugggeneee.journal.widget.v2.refresh',refresh)
                self.assertNotIn('startActivity(',refresh)
                self.assertEqual(manifest.find('uses-permission').get(A+'name'),'android.permission.POST_PROMOTED_NOTIFICATIONS')
    def test_gallery_and_live_use_distinct_native_surfaces(self):
        src=(W/'android_v2/native/JournalWidgetLiveV2.java').read_text()
        self.assertIn('eligibleAt(d,at)',src);self.assertIn('canPostPromotedNotifications()',src)
        self.assertIn('setTimeoutAfter(',src);self.assertNotIn('setCustomContentView',src)
        model=(W/'android_v2/native/JournalWidgetRenderV2.java').read_text();self.assertIn('JournalDayRailV2.geometry(',model);self.assertIn('JournalWidgetStoreV2',model)
        self.assertIn('setTextViewText',model);self.assertNotIn('drawText(',model)
if __name__=='__main__':unittest.main()
