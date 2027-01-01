"""Exercise the exact fixture generators: native input, unchanged screenshots and fake-data tests."""
import plistlib
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT=Path(__file__).resolve().parents[2]
S=ROOT/'scripts/screenshots'
sys.path[:0]=[str(S),str(ROOT/'scripts/video')]
import native
from app_prepare import inject
from app_states import inject as inject_additional
from palette_capture import fixture
from android_app import prepare_wide


class CaptureInputTests(unittest.TestCase):
    def full(self):
        return inject_additional(inject((S/'scenes.dart.in').read_text(),ROOT),ROOT)

    def test_video_calculator_has_a_real_in_scope_pointer_controller(self):
        result=native.instrument(self.full(),'dark',ROOT)
        helper=result.split('Future<void> _gradeCalculator(',1)[1].split('void main() {',1)[0]
        self.assertIn('LiveWidgetController(tester.binding).tap(button)',helper)
        self.assertNotIn('videoGestures.',helper)
        self.assertIn('await tester.enterText(field, goal);',helper)
        self.assertIn('await tester.ensureVisible(button);',helper)
        self.assertIn('LiveTestWidgetsFlutterBindingFramePolicy.fullyLive',result)

    def test_joint_ios_fixture_routes_both_libraries_but_initializes_once(self):
        with tempfile.TemporaryDirectory() as d:
            app=Path(d); folder=app/'integration_test';folder.mkdir()
            main=folder/'journal_screens_test.dart';main.write_text(self.full())
            info=app/'ios/Runner/Info.plist';info.parent.mkdir(parents=True);info.write_bytes(plistlib.dumps({}))
            fixture(app,['default'],True,keep_home_variants=True)
            sources=[main.read_text(),(folder/'journal_palette_landscape_test.dart').read_text()]
            self.assertEqual(sum(s.count('..shouldPropagateDevicePointerEvents = true;') for s in sources),1)
            self.assertNotIn("import 'package:flutter/widgets.dart';",sources[1])
            for s in sources:
                self.assertIn('_JournalCaptureController(tester).tap(',s)
                self.assertIn('Future<void> pump([Duration? duration]) => tester.pump(duration);',s)
                self.assertEqual(s.count('class _JournalCaptureController extends LiveWidgetController'),1)
                self.assertNotRegex(s,r'\btester\.(?:tap|dragFrom)\(')
                self.assertNotIn('fullyLive',s)
                self.assertIn('await tester.pumpAndSettle',s)
                self.assertIn('pointerRouter.addGlobalRoute(checkInputSource)',s)
                self.assertIn('pointerRouter.removeGlobalRoute(checkInputSource)',s)
                self.assertIn('pointerEventSource == TestBindingEventSource.test',s)
                self.assertIn('expect(paintedTestInput, 0',s)

    def test_single_platform_hooks_and_timed_gestures_keep_all_parameters(self):
        from capture_input import native_input
        initial="IntegrationTestWidgetsFlutterBinding.ensureInitialized();"
        src=(S/'landscape.dart.in').read_text()
        for name in ('tapAt','timedDragFrom','flingFrom','createGesture','scrollUntilVisible'):
            src=src.replace('await tester.tap(compact);',f'await tester.{name}(first, second, precise: true);\n          await tester.tap(compact);')
        got=native_input(src)
        for name in ('tapAt','timedDragFrom','flingFrom','createGesture','scrollUntilVisible'):
            self.assertIn(f'_JournalCaptureController(tester).{name}(first, second, precise: true);',got)
        self.assertIn('await tester.pumpAndSettle',got)
        self.assertIn('Future<void> pump([Duration? duration]) => tester.pump(duration);',got)
        self.assertIn('_JournalCaptureController(this.tester) : super(tester.binding);',got)
        self.assertNotIn('binding.endOfFrame',got)
        self.assertNotIn("import 'package:flutter/widgets.dart';",got)
        self.assertIn("import 'package:material_ui/material_ui.dart';",got)
        video=native_input(src,fully_live=True)
        self.assertIn('LiveWidgetController(tester.binding).scrollUntilVisible(',video)
        self.assertNotIn('_JournalCaptureController',video)
        self.assertIn('LiveTestWidgetsFlutterBindingFramePolicy.fullyLive',video)
        self.assertNotIn('framePolicy',got)
        self.assertRaises(ValueError,native_input,got)
        self.assertRaises(ValueError,native_input,src.replace(initial,''))
        self.assertRaises(ValueError,native_input,src.replace('(tester) async {','(different) async {'))
        with tempfile.TemporaryDirectory() as d:
            t=Path(d)/'wide.dart';prepare_wide(t)
            self.assertNotIn('tester.tap(',native_input(t.read_text()))
        for entry in ['android_app.py','record.py']:
            body=(S/entry).read_text()
            self.assertIn('prepare_gallery_input(',body)
        self.assertIn('if supplement is None:',(S/'android_app.py').read_text())
        self.assertIn('if shard() is None:',(S/'record.py').read_text())
        self.assertIn("'scripts/screenshots/capture_input.py'",(ROOT/'.github/workflows/motion-review.yml').read_text())
        self.assertIn("'scripts/screenshots/**'",(ROOT/'.github/workflows/screenshots.yml').read_text())

    def test_real_live_probe_uses_generator_and_always_cleans_fixture(self):
        from capture_input import native_input
        from capture_input_live_probe import run
        template=(S/'capture_input_live_probe.dart.in').read_text()
        for fail in (False, True):
            with tempfile.TemporaryDirectory() as d:
                app=Path(d); (app/'test').mkdir(); calls=[]
                def execute(args, *, cwd, check):
                    self.assertEqual(args[:5], ['flutter','test','--no-pub','--reporter','expanded'])
                    self.assertEqual(cwd, app)
                    self.assertTrue(check)
                    path=app/args[5]; calls.append(path)
                    self.assertEqual(path.read_text(),native_input(template))
                    self.assertIn('_JournalCaptureController(tester).scrollUntilVisible(',path.read_text())
                    self.assertIn('expect(sources.toSet(), {TestBindingEventSource.device});',path.read_text())
                    if fail: raise subprocess.CalledProcessError(1,args)
                if fail:
                    with self.assertRaises(subprocess.CalledProcessError):run(app,execute)
                else:
                    run(app,execute)
                self.assertEqual(len(calls),1)
                self.assertFalse(calls[0].exists())
                self.assertEqual(list((app/'test').iterdir()),[])
        ci=(ROOT/'.github/workflows/ci.yml').read_text()
        self.assertIn('if: matrix.group == 0\n        timeout-minutes: 5\n        run: python3 scripts/screenshots/capture_input_live_probe.py',ci)
