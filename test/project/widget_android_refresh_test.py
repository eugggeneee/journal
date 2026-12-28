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
                bridge=(k/'Widgets.kt').read_text();self.assertIn('JournalWidgetV2Provider.publish',bridge)
                refresh=(k/'WidgetRefreshV2.kt').read_text();self.assertIn('wm.enqueueUniqueWork(unique,ExistingWorkPolicy.REPLACE,request.build())',refresh)
                self.assertIn('old.status=="loading" && now-old.started in 0L until TIMEOUT_MS',refresh)
                self.assertIn('JournalWidgetStoreV2.refreshState(c,day)',refresh)
                self.assertIn('state.epoch!=JournalWidgetStoreV2.currentEpoch(c)',refresh)
                self.assertIn('status == "updated" || status == "unchanged"',refresh)
                native_store=(root/'java/eugggeneee/journal/JournalWidgetStoreV2.java').read_text()
                self.assertIn('((Number)epoch).longValue()==currentEpoch(c)',native_store)

                self.assertIn('eugggeneee.journal.widget.v2.refresh',refresh)
                self.assertNotIn('startActivity(',refresh)
                self.assertEqual(manifest.find('uses-permission').get(A+'name'),'android.permission.POST_PROMOTED_NOTIFICATIONS')
                events=next(r for r in rs if r.get(A+'name')=='.JournalWidgetEventsV2')
                self.assertEqual({a.get(A+'name') for a in events.findall('intent-filter/action')},{
                    'android.intent.action.BOOT_COMPLETED','android.intent.action.MY_PACKAGE_REPLACED',
                    'android.intent.action.DATE_CHANGED','android.intent.action.TIME_SET',
                    'android.intent.action.TIMEZONE_CHANGED'})
                self.assertIn('android.permission.RECEIVE_BOOT_COMPLETED',{
                    p.get(A+'name') for p in manifest.findall('uses-permission')})
                # A native sync acknowledges both its durable snapshot and
                # dispatch to every registered host, not only the first step.
                self.assertIn('JournalWidgetV2Provider.publish(activity.applicationContext,payload)',bridge)
                self.assertIn('!oldPalette.contentEquals(palette)',bridge)
                provider=(root/'java/eugggeneee/journal/JournalWidgetV2Provider.java').read_text()
                self.assertIn('JournalWidgetStoreV2.accept(c,frame)&&all(c,retry,render)',provider)
                self.assertIn('if(!render.render(c,id,k,n))ok=false',provider)
                self.assertIn('if(!ok&&retry)repair(c)',provider)

    def test_single_refresh_vector_is_optical_size_and_theme_derived(self):
        with patch.object(sys,'path',[os.fspath(W),*sys.path]):
            from android_v2.layouts import generated, PALETTES, REFRESH_PATHS
        def luminance(rgb):
            channels=[int(rgb[i:i+2],16)/255 for i in (0,2,4)]
            linear=[x/12.92 if x<=.04045 else ((x+.055)/1.055)**2.4 for x in channels]
            return sum(x*y for x,y in zip(linear,(.2126,.7152,.0722)))
        with tempfile.TemporaryDirectory() as t:
            res=Path(t);generated(res,{'now':'Сейчас'})
            for layout in ('small','short_actions','wide','panel','tall','accessible'):
                root=ET.parse(res/f'layout/v2_widget_{layout}.xml').getroot()
                targets=[el for el in root.iter() if el.get(A+'id')=='@+id/v2_refresh']
                self.assertEqual(len(targets),0 if layout in ('small','short_actions') else 1)
                for target in targets:
                    self.assertEqual(target.tag,'ImageView');self.assertEqual(target.get(A+'layout_width'),'48dp');self.assertEqual(target.get(A+'layout_height'),'48dp')
                    self.assertEqual(target.get(A+'visibility'),'gone');self.assertEqual(target.get(A+'scaleType'),'fitCenter');self.assertIsNone(target.get(A+'text'))
                    self.assertEqual(target.get(A+'importantForAccessibility'),'yes')
            self.assertEqual(set(REFRESH_PATHS),{'ready','loading','success','error'})
            for palette,(bg,fg) in PALETTES.items():
                tone=''.join(f'{round(int(bg[i:i+2],16)*.86+int(fg[i:i+2],16)*.14):02x}' for i in (0,2,4))
                hi,lo=sorted([luminance(tone),luminance(fg)],reverse=True)
                self.assertGreaterEqual((hi+.05)/(lo+.05),3.0,palette)
                for qualifier in ('','-v31','-night-v31') if palette=='materialyou' else ('',):
                    paths=set()
                    for state in REFRESH_PATHS:
                        vector=ET.parse(res/f'drawable{qualifier}/v2_{palette}_refresh_{state}.xml').getroot()
                        self.assertEqual(vector.tag,'vector');self.assertEqual(vector.get(A+'width'),'48dp');self.assertEqual(vector.get(A+'height'),'48dp')
                        self.assertEqual(vector.get(A+'viewportWidth'),'48');self.assertEqual(vector.get(A+'viewportHeight'),'48')
                        surface=vector.find('path');self.assertEqual(surface.get(A+'fillColor'),('@android:color/system_accent1_700' if qualifier=='-night-v31' else '@android:color/system_accent1_200') if qualifier else '#'+tone)
                        self.assertEqual(surface.get(A+'pathData'),'M18,6 H30 Q42,6 42,18 V30 Q42,42 30,42 H18 Q6,42 6,30 V18 Q6,6 18,6Z')
                        glyph=vector.find('group/path');self.assertEqual(glyph.get(A+'strokeColor'),('@android:color/system_accent1_100' if qualifier=='-night-v31' else '@android:color/system_accent1_900') if qualifier else '#'+fg)
                        self.assertEqual(glyph.get(A+'strokeLineCap'),'round');self.assertEqual(glyph.get(A+'strokeLineJoin'),'round');paths.add(glyph.get(A+'pathData'))
                    self.assertEqual(len(paths),4)
        renderer=(W/'android_v2/native/JournalWidgetRenderV2.java').read_text()
        self.assertEqual(renderer.count('v.setOnClickPendingIntent(R.id.v2_refresh,'),1)
        self.assertEqual(renderer.count('v.setImageViewResource(R.id.v2_refresh,'),1)
        self.assertNotIn('setTextViewText(R.id.v2_refresh',renderer)
        self.assertIn('if(interactive)v.setOnClickPendingIntent(R.id.v2_refresh,JournalWidgetV2Provider.refresh(c,id,day))',renderer)
        self.assertIn('!strict&&!m.refreshDay.isEmpty()',renderer)
        model=(W/'android_v2/native/JournalWidgetModelV2.java').read_text()
        self.assertIn('new Row("≡","Изменения в расписании"',model)
    def test_gallery_and_live_use_distinct_native_surfaces(self):
        src=(W/'android_v2/native/JournalWidgetLiveV2.java').read_text()
        self.assertIn('eligibleAt(d,at)',src);self.assertIn('canPostPromotedNotifications()',src)
        self.assertIn('setTimeoutAfter(',src);self.assertNotIn('setCustomContentView',src)
        self.assertIn('value.hasPromotableCharacteristics()',src)
        self.assertIn('awaitNotification(c,token,w.checkAt)',src)
        self.assertIn('integral(req.get("segmentEndMs"),w.segmentEnd)',src)
        self.assertIn('sessionMatches(window(c,System.currentTimeMillis()),prefs(c).getAll())',src)
        self.assertIn('putLong(EPOCH_KEY,w.epoch).putLong(SLOT_END,w.slotEnd)',src)
        self.assertIn('Math.min(p.end,Math.min(expiry,snap.optLong("validUntilMs")))',src)
        self.assertIn('setTimeoutAfter(Math.max(1L,w.checkAt-at))',src)
        self.assertIn('setWhen(w.segmentEnd)',src)
        self.assertIn('activeToken(c,token,previous)',src)
        self.assertIn('putLong(SAVED_DEADLINE,w.checkAt)',src)
        self.assertIn('at>=deadline(state)',src)

        self.assertIn('appendPath(token)',src)
        self.assertIn('stopMatches(prefs(c).getAll(),token)',src)
        events=(W/'android_v2/native/JournalWidgetEventsV2.java').read_text()
        self.assertIn('stopIfToken(app,i.getStringExtra(JournalWidgetLiveV2.TOKEN))',events)
        provider=(W/'android_v2/native/JournalWidgetV2Provider.java').read_text()
        self.assertIn('nextBoundary(c,now)',provider)
        self.assertIn('!pinned&&liveBoundary==Long.MAX_VALUE',provider)
        bridge=(W/'android_v2/Widgets.kt').read_text()
        for method in ('trackingStatus','stopTracking'):
            self.assertIn('"'+method+'" -> JournalWidgetV2Provider.EXEC.execute',bridge)
        self.assertIn('JournalWidgetLiveV2.track(activity.applicationContext,required)',bridge)
        editor=(W/'android_v2/native/JournalWidgetConfigureV2.java').read_text()
        self.assertIn('boolean requestedStop=tracking[0];live.setEnabled(false)',editor)
        self.assertIn('requestedStop?JournalWidgetLiveV2.stop(app):JournalWidgetLiveV2.track(app,null)',editor)

        model=(W/'android_v2/native/JournalWidgetRenderV2.java').read_text();self.assertIn('JournalDayRailV2.geometry(',model);self.assertIn('JournalWidgetStoreV2',model)
        self.assertIn('setTextViewText',model);self.assertNotIn('drawText(',model)
if __name__=='__main__':unittest.main()
