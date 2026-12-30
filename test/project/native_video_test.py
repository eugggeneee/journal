import copy
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/video'))
import native
import video_manifest as verify
from video_profiles import PROFILES,profile as select_profile,require_compatible
from wide_fixture import ids as wide_ids
from app_prepare import inject
from app_states import inject as inject_additional


class NativeVideoTest(unittest.TestCase):
    def test_video_uses_existing_binding_and_device_controller(self):
        source=(ROOT/'scripts/video/motion_review.dart.in').read_text()
        result=native.video_binding(source)
        self.assertIn('IntegrationTestWidgetsFlutterBinding.ensureInitialized()',result)
        self.assertNotIn('extends IntegrationTestWidgetsFlutterBinding',result)
        self.assertIn('final videoGestures = LiveWidgetController(t.binding);',result)
        self.assertIn('..shouldPropagateDevicePointerEvents = true;',result)
        for action in ('tap','startGesture','timedDragFrom','scrollUntilVisible'):
            self.assertIn('videoGestures.'+action+'(',result)
            self.assertNotIn('t.'+action+'(',result)
        self.assertIn('await t.pump()',result)
        with self.assertRaises(ValueError):
            native.video_binding(source.replace("(t) async {","(other) async {"))

    def test_exact_current_fixture(self):
        source=(ROOT/'scripts/screenshots/scenes.dart.in').read_text()
        full=inject_additional(inject(source,ROOT),ROOT)
        for theme in ('light','dark'):
            value=native.instrument(full,theme)
            self.assertIn(f"for (final brightness in ['{theme}']) {{",value)
            self.assertIn('Duration(milliseconds: 850)',value)
            self.assertIn('Duration(milliseconds: 16)',value)
            self.assertIn('LiveTestWidgetsFlutterBindingFramePolicy.fullyLive',value)
        with self.assertRaises(ValueError): native.instrument(full,'auto')
        with self.assertRaises(ValueError): native.instrument('unknown','light')

    def test_historical_unused_fixture_scaffolding(self):
        source=(ROOT/'scripts/screenshots/scenes.dart.in').read_text()
        imports="import 'package:journal/ui/schedule/week_view.dart';\n"
        prior='      final priorTab = tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;\n'
        source=imports+source.replace('    final store = await fixture();','    final store = await fixture();\n'+prior,1)
        changed=native.instrument(source,'dark')
        self.assertNotIn(imports,changed)
        self.assertNotIn(prior,changed)

    def test_exact_historical_folded_countdown_caption(self):
        marker="find.text('1:01 ч:мин до начала')"
        with tempfile.TemporaryDirectory() as t:
            app=Path(t);card=app/'lib/ui/home/day_card.dart';card.parent.mkdir(parents=True)
            card.write_text("final durationLabel = showHours ? '$hours:$minuteDigits мин' : '$minutes мин';")
            self.assertEqual(native.historical_countdown(marker,app),"find.text('1:01 мин до начала')")
            card.write_text("final unitLabel=showHours ? 'ч:мин' : 'мин';")
            self.assertEqual(native.historical_countdown(marker,app),marker)

    def test_plan_pins_release_profile_and_recipe(self):
        with patch.object(native,'identify',return_value={'channel':'beta','tag':'v1.1.1-beta.27','sha':'a'*40, 'assets':{},'release_id':1}) as identify:
            p=native.plan('beta','v1.1.1-beta.27','a'*40,'b'*40,'ios','dark','macos-15')
            identify.assert_called_once_with('beta','v1.1.1-beta.27','a'*40)
        original=p.pop('key')
        self.assertEqual(original,hashlib.sha256(json.dumps(p,sort_keys=True).encode()).hexdigest())
        for args in (('beta','','a'*40,'b'*40,'android','light','macos-15'),
                     ('beta','x','','b'*40,'unknown','light','macos-15'),
                     ('beta','x','','abc','ios','light','macos-15')):
            with self.assertRaises(ValueError): native.plan(*args)

    def test_reuse_exact_only(self):
        identity={'recipe':'b'*40,'platform':'ios','profile':'phone-landscape','theme':'dark','key':'a'*64}
        run={'id':73,'status':'completed','conclusion':'success','event':'workflow_dispatch',
             'path':'.github/workflows/native-video.yml','head_sha':'b'*40,'run_attempt':2}
        artifact={'id':42,'name':'journal-video-ios-phone-landscape-dark-'+'a'*64+'-a1','expired':False,'digest':'sha256:'+'1'*64}
        def get(path):
            if path=='actions/runs/73':return run
            return {'total_count':1,'artifacts':[artifact]}
        self.assertIsNone(native.reusable(identity,'',get))
        self.assertEqual(native.reusable(identity,'73',get),{'run':'73','id':'42','attempt':'1'})
        for row,field,value in ((run,'head_sha','c'*40),(run,'conclusion','failure'),
                                (artifact,'expired',True),(artifact,'name','other'),(artifact,'name','journal-video-ios-tablet-landscape-dark-'+'a'*64+'-a1'),
                                (artifact,'digest','invalid')):
            old=row[field];row[field]=value
            with self.subTest(field=field),self.assertRaises(ValueError):native.reusable(identity,'73',get)
            row[field]=old
        with self.assertRaises(ValueError):native.reusable(identity,'../73',get)

    def test_fail_closed_missing_duplicate_scene(self):
        writer=native.Chapters({'light/home'},Path('.'),'ios','device',(1206,2622))
        with self.assertRaises(ValueError):writer.scene('dark/home')
        writer.seen.add('light/home')
        with self.assertRaises(ValueError):writer.scene('light/home')
        writer.seen.clear()
        with self.assertRaises(ValueError):writer.finish()

    def artifact(self,root):
        identity={'schema':'journal-native-video-v1','sha':'a'*40,'recipe':'b'*40,
                  'tag':'v1.1.1-beta.27','platform':'android','profile':'phone-portrait','theme':'light','channel':'beta',
                  'release_id':1,'runner':'ubuntu-latest','assets':{
                    'Journal-v1.1.1-beta.27-android.apk':'sha256:'+'1'*64,
                    'Journal-v1.1.1-beta.27-ios.ipa':'sha256:'+'2'*64}}
        key=hashlib.sha256(json.dumps(identity,sort_keys=True).encode()).hexdigest()
        identity['key']=key
        (root/'chapter-001.mp4').write_bytes(b'test only, not a real recording')
        (root/'installed.json').write_text(json.dumps({'installedSHA256':'a'*64}))
        proof={'identity':identity,'run':'73','attempt':'1','startedUtc':'2026-01-01T00:00:00+00:00','finishedUtc':'2026-01-01T00:01:00+00:00','sceneCount':1,'expectedScenes':['light/home'],
           'installedSHA256':verify.sha(root/'installed.json'),'fixtureSHA256':'c'*64,'baseFixtureSHA256':'c'*64,'lockSHA256':'d'*64,'sourceLockSHA256':hashlib.sha256(b'actual lock').hexdigest(),
           'device':{'profile':'phone-portrait','model':'Pixel 10','orientation':'portrait','nativeFramebuffer':[1080,2424],
                     'videoFramebuffer':[720,1616],'environment':'Android Emulator','api':'36','fingerprint':'test/fixture',
                     'configSHA256':'c'*64,'flutterView':{'widthPixels':1080,'heightPixels':2350,'devicePixelRatio':2.5}},
           'chapters':[{'file':'chapter-001.mp4','started':0,'ended':2,'durationSeconds':2,
                        'width':720,'height':1616,'encodedWidth':720,'encodedHeight':1616,'rotationDegrees':0,'frames':60,'measuredFps':30,'maxInterframeSeconds':.1,
                        'sha256':verify.sha(root/'chapter-001.mp4'),'bytes':(root/'chapter-001.mp4').stat().st_size,
                        'scenes':[{'id':'light/home','wallOffsetSeconds':1}]}]}
        return key,proof

    def test_manifest_and_exact_bytes(self):
        with tempfile.TemporaryDirectory() as t:
            root=Path(t);key,p=self.artifact(root); manifest=root/'manifest.json'
            manifest.write_text(json.dumps(p));verify.verify(root,key,run='73',attempt='1')
            with self.assertRaises(ValueError):verify.verify(root,key,run='74')
            with self.assertRaises(ValueError):verify.verify(root,key,attempt='2')
            for pat in ('duplicate','wrong_scene','wrong_hash','bad_timing','wrong_geometry','wrong_key','wrong_profile','wrong_rotation'):
                broken=copy.deepcopy(p); chapter=broken['chapters'][0]
                if pat=='duplicate':chapter['scenes'].append(chapter['scenes'][0])
                if pat=='wrong_scene':chapter['scenes'][0]['id']='light/other'
                if pat=='wrong_hash':chapter['sha256']='f'*64
                if pat=='bad_timing':chapter['scenes'][0]['wallOffsetSeconds']=999
                if pat=='wrong_geometry':chapter['height']=1300
                if pat=='wrong_key':broken['identity']['key']='f'*64
                if pat=='wrong_profile':broken['device']['profile']='tablet-landscape'
                if pat=='wrong_rotation':chapter['rotationDegrees']=90
                manifest.write_text(json.dumps(broken))
                with self.subTest(pat=pat),self.assertRaises(ValueError):verify.verify(root,key)
            manifest.write_text(json.dumps(p));(root/'unexpected.txt').write_text('x')
            with self.assertRaises(ValueError):verify.verify(root,key)

    def test_profiles_and_exact_landscape_catalog(self):
        self.assertEqual(len(PROFILES),6)
        self.assertEqual(select_profile('ios','tablet-landscape')['nativeFramebuffer'],(2360,1640))
        self.assertEqual(select_profile('android','tablet-landscape')['encodedFramebuffer'],(1280,800))
        with self.assertRaises(ValueError): select_profile('android','ipad')
        template=(ROOT/'scripts/screenshots/landscape.dart.in').read_text()
        for platform in ('ios','android'):
            fixture=native.instrument_landscape(template,ROOT,platform,'dark')
            self.assertIn("for (final (mode, theme) in [('dark', 2)])",fixture)
            self.assertIn('LiveTestWidgetsFlutterBindingFramePolicy.fullyLive',fixture)
            self.assertEqual('Future<void> calibrate' in fixture,platform=='ios')
            self.assertEqual('x-journal-native-dpr' in fixture,platform=='android')
            for id in wide_ids(ROOT):self.assertIn("'"+id+"'",fixture)
            self.assertNotIn('orientation-probe',wide_ids(ROOT))
            self.assertIn('widget-catalog',wide_ids(ROOT))
        self.assertEqual(len(wide_ids(ROOT)),21)

    def test_known_historical_compact_overflow_rejected_before_runner(self):
        sha='007c3efcec2b79f11f93aa5964d01253cf65dcfd'
        with self.assertRaisesRegex(ValueError,'schedule layout overflow'):
            require_compatible(sha,'ios','phone-landscape')
        for platform,selected in PROFILES:
            if (platform,selected)!=('ios','phone-landscape'):
                require_compatible(sha,platform,selected)
            require_compatible('a'*40,platform,selected)
        with patch.object(native,'identify',return_value={'channel':'stable','tag':'v1.1.0','sha':sha,'assets':{},'release_id':1}):
            with self.assertRaisesRegex(ValueError,'schedule layout overflow'):
                native.plan('stable','v1.1.0',sha,'b'*40,'ios','dark','macos-15','phone-landscape')

    def test_landscape_manifest_rotation_and_missing_route(self):
        with tempfile.TemporaryDirectory() as t:
            root=Path(t);_,p=self.artifact(root); identity=p['identity'];identity.pop('key')
            identity.update(platform='ios',profile='tablet-landscape',runner='macos-26-intel')
            key=hashlib.sha256(json.dumps(identity,sort_keys=True).encode()).hexdigest();identity['key']=key
            p['device']={'profile':'tablet-landscape','model':'iPad (A16)','orientation':'landscape',
                         'nativeFramebuffer':[2360,1640],'videoFramebuffer':[2360,1640],
                         'environment':'iOS Simulator','os':'26.2','videoOrientation':{'rawSize':[1640,2360],
                             'rotationDegrees':90,'calibrationVideoSHA256':'a'*64,'calibrationFrameSHA256':'b'*64}}
            expected=sorted('light/'+x for x in wide_ids(ROOT));p['expectedScenes']=expected;p['sceneCount']=len(expected)
            (root/'installed.json').write_text(json.dumps({'tag':identity['tag'],'sourceSHA':identity['sha'],
                'recipeSHA':identity['recipe'],'model':'iPad (A16)','bundleID':'eugggeneee.journal',
                'fixtureSHA256':p['baseFixtureSHA256'],'sourceLockSHA256':p['sourceLockSHA256'],
                'runtime':'com.apple.CoreSimulator.SimRuntime.iOS-26-2',
                'installedSHA256':{'Info.plist':'1'*64,'Runner':'2'*64,'App.framework/App':'3'*64}}))
            p['installedSHA256']=verify.sha(root/'installed.json')
            c=p['chapters'][0];c.update(width=2360,height=1640,encodedWidth=1640,encodedHeight=2360,rotationDegrees=90,
               nativeSHA256='a'*64,nativePacketSHA256='b'*64,containerOrientationChanged=True,
               scenes=[{'id':k,'wallOffsetSeconds':1} for k in expected])
            m=root/'manifest.json';m.write_text(json.dumps(p));verify.verify(root,key)
            for mutate in ('route','calibration','raw-size','packet'):
                broken=copy.deepcopy(p);part=broken['chapters'][0]
                if mutate=='route':
                    broken['expectedScenes'].remove('light/home');broken['sceneCount']-=1
                    part['scenes']=[x for x in part['scenes'] if x['id']!='light/home']
                if mutate=='calibration':broken['device']['videoOrientation']['rotationDegrees']=0
                if mutate=='raw-size':part['encodedHeight']=1640
                if mutate=='packet':part['nativePacketSHA256']='broken'
                m.write_text(json.dumps(broken))
                with self.subTest(mutate=mutate),self.assertRaises(ValueError):verify.verify(root,key)

    def test_coverage_readback_recomputes_source_even_if_manifest_self_consistent(self):
        with tempfile.TemporaryDirectory() as t:
            root=Path(t);key,p=self.artifact(root);(root/'manifest.json').write_text(json.dumps(p))
            with patch.object(verify.subprocess,'check_output',side_effect=lambda *a,**k: 'a'*40+'\n' if k.get('text') else b'actual lock'):
                with patch.object(native,'scenes',return_value=['home']):verify.verify(root,key,app=Path('/exact'))
                with patch.object(native,'scenes',return_value=['home','schedule']):
                    with self.assertRaisesRegex(ValueError,'exact release scene'):verify.verify(root,key,app=Path('/exact'))
            with patch.object(verify.subprocess,'check_output',return_value='e'*40+'\n'):
                with self.assertRaisesRegex(ValueError,'different release'):verify.verify(root,key,app=Path('/wrong'))

    def test_orientation_remux_rejects_changed_native_packets(self):
        import video_orientation as orientation
        with tempfile.TemporaryDirectory() as t:
            path=Path(t)/'chapter.mp4';path.write_bytes(b'raw packets only fixture')
            with patch.object(orientation,'stream',side_effect=[((1640,2360),0),((1640,2360),90)]), \
                 patch.object(orientation,'packet_hash',side_effect=['a'*64,'b'*64]), \
                 patch.object(orientation.subprocess,'check_output',return_value='-display_rotation'), \
                 patch.object(orientation.subprocess,'run'):
                with self.assertRaisesRegex(ValueError,'Lossless orientation proof failed'):
                    orientation.normalize(path,{'rawSize':[1640,2360],'rotationDegrees':90})
            self.assertEqual(path.read_bytes(),b'raw packets only fixture')

    def test_workflow_native_only_readback_and_pinned(self):
        w=(ROOT/'.github/workflows/native-video.yml').read_text()
        self.assertIn('workflow_dispatch:',w)
        self.assertIn('disable-animations: false',w)
        self.assertIn('retention-days: 7',w)
        self.assertIn('readback:',w)
        self.assertIn('contents: read',w)
        self.assertNotIn('contents: write',w)
        for line in w.splitlines():
            if 'uses:' in line:self.assertRegex(line,r'@[a-f0-9]{40}$')

if __name__=='__main__':unittest.main()
