"""Generated resources and real Android host proof contract, not painted mockups."""
from pathlib import Path
from tempfile import TemporaryDirectory
import sys
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET

ROOT=Path(__file__).resolve().parents[2]
W=ROOT/'scripts/widgets'
A='{http://schemas.android.com/apk/res/android}'
class NativeAndroidTypography(unittest.TestCase):
    def test_only_native_timer_digits_use_the_exact_resource(self):
        with patch.object(sys,'path',[str(W),*sys.path]):
            from android_v2.layouts import generated
        with TemporaryDirectory() as t:
            res=Path(t)
            generated(res,{'now':'Сейчас'})
            timers=[]
            for xml in res.glob('layout*/**/*.xml'):
                for element in ET.parse(xml).iter('TextView'):
                    family=element.get(A+'fontFamily')
                    if family is None:
                        # One weight spacer is an empty TextView.
                        self.assertIsNone(element.get(A+'id'))
                        continue
                    if family=='@font/journal_timer':
                        self.assertEqual(element.get(A+'id'),'@+id/v2_countdown')
                        self.assertEqual(xml.parent.name,'layout-v26')
                        self.assertEqual(element.get(A+'maxLines'),'1')
                        self.assertNotEqual(element.get(A+'textStyle'),'bold')
                        timers.append(xml.name)
                    else:
                        self.assertEqual(family,'sans-serif',(xml,element.attrib))
                        self.assertIsNone(element.get(A+'fontVariationSettings'))
            self.assertEqual(set(timers),{
                'v2_widget_short_timer.xml','v2_widget_wide.xml','v2_widget_panel.xml',
                'v2_widget_tall.xml','v2_widget_accessible.xml',
            })
            for filename in timers:
                modern=ET.parse(res/'layout-v26'/filename)
                legacy=ET.parse(res/'layout'/filename)
                digit=next(el for el in modern.iter('TextView') if el.get(A+'id')=='@+id/v2_countdown')
                digit.set(A+'fontFamily','sans-serif')
                self.assertEqual(ET.tostring(modern.getroot()),ET.tostring(legacy.getroot()))
            short=ET.parse(res/'layout-v26/v2_widget_short_timer.xml')
            ids={el.get(A+'id'):el for el in short.iter('TextView')}
            for key in ('v2_countdown','v2_unit','v2_kicker','v2_title','v2_detail'):
                self.assertIn('@+id/'+key,ids)
            self.assertEqual(ids['@+id/v2_unit'].get(A+'fontFamily'),'sans-serif')
    def test_upgrade_installs_byte_identical_brand_and_removes_only_stale_native_body(self):
        with patch.object(sys,'path',[str(W),*sys.path]):
            from android_v2 import install_project
        with TemporaryDirectory() as t:
            project=Path(t)
            root=project/'android/app/src/main'
            k=root/'kotlin/eugggeneee/journal';k.mkdir(parents=True)
            (k/'MainActivity.kt').write_text('class MainActivity {\n    override fun configureFlutterEngine(flutterEngine: FlutterEngine){\n        super.configureFlutterEngine(flutterEngine)\n    }\n}')
            (root/'AndroidManifest.xml').write_text('<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application android:name="${applicationName}"/></manifest>')
            (root.parent.parent/'build.gradle.kts').write_text('plugins{}')
            fonts=project/'assets/fonts';fonts.mkdir(parents=True)
            font=(ROOT/'assets/fonts/JournalTimerDigits-Regular.ttf').read_bytes()
            (fonts/'JournalTimerDigits-Regular.ttf').write_bytes(font)
            (fonts/'RobotoFlex.ttf').write_bytes(b'Flutter asset untouched')
            native=root/'res/font';native.mkdir(parents=True)
            (native/'journal_roboto_flex.ttf').write_bytes(b'retired widget body font')
            (native/'unrelated.ttf').write_bytes(b'keep me')
            install_project(project);install_project(project)
            self.assertEqual((native/'journal_timer.ttf').read_bytes(),font)
            self.assertFalse((native/'journal_roboto_flex.ttf').exists())
            self.assertEqual((native/'unrelated.ttf').read_bytes(),b'keep me')
            self.assertEqual((fonts/'RobotoFlex.ttf').read_bytes(),b'Flutter asset untouched')
    def test_exact_brand_file_install_and_native_measured_proof(self):
        installer=(W/'android_v2/__init__.py').read_text()
        self.assertIn("shutil.copyfile(project/'assets/fonts/JournalTimerDigits-Regular.ttf',root/'res/font/journal_timer.ttf')",installer)
        self.assertIn("(root/'res/font/journal_roboto_flex.ttf').unlink(missing_ok=True)",installer)
        renderer=(W/'android_v2/native/JournalWidgetRenderV2.java').read_text()
        self.assertIn('getFont(R.font.journal_timer)',renderer)
        self.assertIn('Typeface.create("sans-serif",Typeface.NORMAL)',renderer)
        self.assertIn('TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP',renderer)
        self.assertIn('measuredTimer(',renderer)
        self.assertIn('timerWidth(',renderer)
        self.assertNotIn('drawText(',renderer)
        probe=(ROOT/'scripts/acceptance/Probe.java').read_text()
        self.assertIn('nativeTypography(child,id("v2_countdown"),brand,filename)',probe)
        self.assertIn('digits.getText().toString().equals(projected.number)',probe)
        self.assertIn('unit.getText().toString().equals(projected.unit)',probe)
        self.assertIn('sameFace(digits,brand,"0123456789:")',probe)
        self.assertIn('fill.getDefaultColor()==expectedColor',probe)
    def test_primary_preview_color_matches_host_on_both_platforms(self):
        with patch.object(sys,'path',[str(ROOT/'scripts/acceptance'),*sys.path]):
            from cases_v2 import manifest,KINDS,ANDROID,IOS
        for device,families in (('pixel_6',ANDROID),('pixel_tablet',ANDROID),('iPhone',IOS),('iPad',IOS)):
            allcases=manifest(device)
            primary={c['id']:c for c in allcases}
            checked=0
            for kind in KINDS:
                for family in families:
                    for tone in ('light','dark'):
                        row=primary.get(f'{kind}-{family}-{tone}')
                        if row is not None:
                            self.assertEqual(row['options']['color'],tone,row['id'])
                            self.assertEqual(row['theme'],tone,row['id'])
                            checked+=1
            self.assertGreater(checked,0,device)

if __name__=='__main__':unittest.main()
