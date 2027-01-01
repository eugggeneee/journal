"""Host-only unit fixtures: never accepted as native review evidence."""
from pathlib import Path
import subprocess
import tempfile
import sys
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/video'))
import motion_review as review


class MotionReviewTest(unittest.TestCase):
    def test_ios_build_timeout_is_terminal_before_boot_or_tour(self):
        import ios_capture_supervisor as supervisor
        import record

        with tempfile.TemporaryDirectory() as tmp, patch.dict(review.os.environ,
                GITHUB_ACTIONS='true', RUNNER_ENVIRONMENT='github-hosted',
                SOURCE_SHA='test', RECIPE_SHA='test'):
            app = Path(tmp)
            out = app/'result'
            out.mkdir()
            db = app/'build/ios/XCBuildData/build.db'
            db.parent.mkdir(parents=True)
            db.touch()
            failure = subprocess.TimeoutExpired(review.IOS_BUILD, 1800)

            def inspect(*args, **kwargs):
                if args[0] == 'ps':
                    return ' 123 12 1 30:00 /path/xcodebuild\n 45 2 1 10:20 other'
                return '' if 'diff' in args else 'test'

            with patch.object(review,'read',side_effect=inspect), \
                    patch.object(supervisor,'run_native_command',side_effect=failure) as build, \
                    patch.object(supervisor,'guarded_capture') as tour, \
                    patch.object(record,'create_device') as boot, \
                    patch.object(subprocess,'run',return_value=Mock(returncode=0,stdout='123\n')) as probe:
                with self.assertRaises(subprocess.TimeoutExpired):
                    review.ios_launch_build(app,out)
                build.assert_called_once_with(review.IOS_BUILD,app,out/'ios-launch-build.log',1800)
                boot.assert_not_called()
                tour.assert_not_called()
                self.assertEqual(probe.call_args.args[0], ['lsof','-nP','-t',str(db)])
                failure = review.json.loads((out/'ios-launch-failure.json').read_text())
                self.assertEqual(failure['workers'],['123 12 1 30:00 /path/xcodebuild'])
                self.assertEqual(failure['databases']['build/ios/XCBuildData/build.db']['openPids'],[123])

    def test_ios_missing_split_launch_admission_fails_before_simulator_or_tour(self):
        import ios_launch_handoff as handoff
        import record
        with tempfile.TemporaryDirectory() as tmp,patch.dict(review.os.environ,
                GITHUB_ACTIONS='true', RUNNER_ENVIRONMENT='github-hosted', SOURCE_SHA='test', RECIPE_SHA='test'):
            app=Path(tmp);out=app/'result';original=ValueError('missing verified producer')
            with patch.object(review,'read',side_effect=lambda *a,**k:'' if 'diff' in a else 'test'), \
                    patch.object(handoff,'retain',side_effect=original), \
                    patch.object(review,'ios_launch_build') as local_build, \
                    patch.object(record,'create_device') as simulator,self.assertRaises(ValueError) as got:
                review.capture(app,out,'ios',True)
            self.assertIs(got.exception,original)
            simulator.assert_not_called();local_build.assert_not_called()
            self.assertIn('launch-handoff', (out/'failure.txt').read_text())

    def test_ios_only_accepts_fresh_compiled_launch_executable(self):
        import ios_capture_supervisor as supervisor

        with tempfile.TemporaryDirectory() as tmp, patch.object(review,'read',return_value=''), \
                patch.object(supervisor,'run_native_command') as build:
            app = Path(tmp)
            binary = app/review.IOS_BUNDLE/'Runner'
            with self.assertRaisesRegex(ValueError,'Missing launch executable'):
                review.ios_launch_build(app,app)

            def compile_runner(*args):
                binary.parent.mkdir(parents=True)
                binary.touch()

            build.side_effect = compile_runner
            review.ios_launch_build(app,app)
            with self.assertRaisesRegex(ValueError,'clean launch build'):
                review.ios_launch_build(app,app)
            self.assertEqual(build.call_count,2)

    def test_build_uses_same_android_home_before_emulator_and_binds_installed_bytes(self):
        workflow = (ROOT/'.github/workflows/motion-review.yml').read_text()
        producer = (ROOT/'.github/workflows/android-motion-launch.yml').read_text()
        self.assertIn('motion_review.py build-launch --app capture-app',producer)
        self.assertNotIn('motion_review.py build-launch --app capture-app',workflow)
        step = workflow.index('android_launch_handoff.py consume')
        self.assertLess(workflow.index('>> "$GITHUB_ENV"'),step)
        self.assertLess(step,workflow.index('uses: reactivecircus/android-emulator-runner'))
        with tempfile.TemporaryDirectory() as tmp, patch.dict(review.os.environ,
                RUNNER_TEMP=tmp, SOURCE_SHA='source', RECIPE_SHA='recipe', PLATFORM='android'):
            app = Path(tmp)
            observer = app/review.LAUNCH
            observer.parent.mkdir()
            observer.write_bytes((review.HERE/'motion_review_launch.dart.in').read_bytes())
            apk = app/'build/app/outputs/flutter-apk/app-debug.apk'
            apk.parent.mkdir(parents=True)
            def git(*args,cwd):
                return 'source' if cwd == app else 'recipe'
            with patch.object(review,'read',side_effect=git), patch.object(
                    review.subprocess,'run',side_effect=lambda *a,**k:apk.write_bytes(b'unit')) as build:
                self.assertEqual(review.launch_apk(app,build=True),apk)
                self.assertEqual(review.launch_apk(app,build=False),apk)
                for file in (apk,observer):
                    saved = file.read_bytes()
                    file.write_bytes(b'changed')
                    with self.assertRaises(ValueError):
                        review.launch_apk(app,build=False)
                    file.write_bytes(saved)
                with self.assertRaises(ValueError):
                    review.launch_apk(app,build=True)
                build.assert_called_once_with(review.ANDROID_BUILD,cwd=app,check=True,timeout=1800)

    def test_temporary_anr_cannot_be_passed_as_host_readiness(self):
        with patch.object(review,'read',side_effect=[
            'mCurrentFocus=Window{unit u0 Application Not Responding: com.google.android.apps.nexuslauncher}',
            'mCurrentFocus=Window{unit u0 com.android.settings/.Settings}']):
            with self.assertRaisesRegex(ValueError, 'ANR'):
                review.foreground(['adb'],review.SETTINGS)

    def test_only_enabled_launcher_alias_from_live_query(self):
        adb = ['adb', '-s', 'emulator-5554']
        for alias in ['eugggeneee.journal/.Icon_default',
                      'eugggeneee.journal/eugggeneee.journal.Icon_dark']:
            with self.subTest(alias=alias):
                query = Mock(return_value=alias)
                launch = review.launcher_command(adb, query)
                query.assert_called_once_with(*adb, 'shell', 'cmd', 'package',
                    'query-activities', '--components', '--query-flags', '0',
                    '--user', 'current', '-a', review.MAIN, '-c', review.LAUNCHER,
                    '-p', review.PACKAGE_ID)
                self.assertEqual(launch[-2:], ['-n', alias])
                self.assertIn('0x10200000', launch)
        for output in ['', 'No activities found', 'other/.Icon_default',
                       'eugggeneee.journal/.MainActivity',
                       'eugggeneee.journal/.Icon_default\neugggeneee.journal/.Icon_dark',
                       'eugggeneee.journal/.Icon_default; command']:
            with self.subTest(output=output), self.assertRaises(ValueError):
                review.launcher_command(adb, Mock(return_value=output))

    def test_launch_command_does_not_hide_failure(self):
        cmd = ['simctl', 'launch', 'unit-fixture']
        with patch.object(review.subprocess, 'run', return_value=subprocess.CompletedProcess(cmd, 0, 'unit: 42\n', '')) as run:
            self.assertEqual(review.launch_status(cmd, 210), 'unit: 42')
            run.assert_called_once_with(cmd, capture_output=True, text=True, timeout=210)
        with patch.object(review.subprocess, 'run', return_value=subprocess.CompletedProcess(cmd, 1, 'Unable to resolve', 'stderr')):
            with self.assertRaisesRegex(RuntimeError, 'Unable to resolve.*stderr'):
                review.launch_status(cmd, 90)
        with patch.object(review.subprocess, 'run', side_effect=subprocess.TimeoutExpired(cmd, 210)):
            with self.assertRaises(subprocess.TimeoutExpired):
                review.launch_status(cmd, 210)

    def test_settings_and_return_must_have_unique_foreground(self):
        focus = 'mCurrentFocus=Window{unit u0 eugggeneee.journal/.MainActivity}'
        overlay = 'mCurrentFocus=Window{unit u0 Application Not Responding: com.google.android.apps.nexuslauncher}'
        settings = 'mCurrentFocus=Window{unit u0 com.android.settings/.Settings}'
        with patch.object(review, 'read', return_value=overlay):
            with self.assertRaises(ValueError):
                review.foreground(['adb'], review.PACKAGE_ID, timeout=0)
        with patch.object(review, 'read', return_value=settings):
            self.assertEqual(review.foreground(['adb'], review.SETTINGS), [settings])
        for invalid in ([],[focus, overlay],[settings],[focus.replace('journal/', 'journal.other/')]):
            self.assertFalse(review.focus_matches(invalid, review.PACKAGE_ID))

    def test_missing_resume_restart_or_false_background_is_rejected(self):
        first = dict(pid=11, rss=10, entryUs=10, afterFirstRasterUs=11, hostUs=12, pausedUs=0,
                     resumedUs=0, focus=['mCurrentFocus=Window{u0 eugggeneee.journal/.MainActivity}'],
                     osPid=11, response='eugggeneee.journal: 11')
        for ios in (False, True):
            settings = 'com.apple.Preferences: 4' if ios else ['mCurrentFocus=Window{u0 com.android.settings/.Settings}']
            second = dict(first, pausedUs=14, resumedUs=16, entryUs=17, afterFirstRasterUs=18,
                          background=settings, pausedPid=11)
            review.lifecycle(dict(cold=first, resume=second), ios)
            with self.assertRaises(ValueError):
                review.lifecycle(dict(cold=first), ios)
            for change in [dict(pid=12), dict(resumedUs=0), dict(pausedUs=0), dict(entryUs=13),
                           dict(background='other: 4' if ios else first['focus']),
                           dict(response='other: 11') if ios else dict(pausedPid=12)]:
                with self.subTest(ios=ios, change=change), self.assertRaises(ValueError):
                    review.lifecycle(dict(cold=first, resume=second | change), ios)

    def test_tour_executes_before_strict_launch_video_validation(self):
        source = Path(review.__file__).read_text()
        self.assertNotIn('KEYCODE_HOME', source)
        self.assertIn("for stage in ('measured', 'recorded')", source)
        self.assertIn("if stage == 'recorded':\n                    video.scene(name)", source)
        self.assertLess(source.index('chapters = writer.finish()'), source.index('chapters=video.finish()'))
        self.assertIn("dump(directory/'lifecycle.json', result)", source)
        self.assertIn("raise RuntimeError('Launch gate failed independently", source)
        self.assertIn('pristine=lambda: not tour_activity and not events and not observe_install.started', source)
        self.assertIn('launch_timeout=300, total_timeout=4100', source)

    def test_ios_recorder_waits_for_first_frame_and_fails_closed(self):
        from tempfile import TemporaryFile
        from native import wait_for_first_frame
        process = Mock()
        process.poll.return_value = None
        with TemporaryFile() as log:
            log.write(b'Recording request accepted\\n')
            log.flush()
            with self.assertRaises(TimeoutError):
                wait_for_first_frame(process, log, timeout=0)
            log.write(b'Recording started\\n')
            log.flush()
            wait_for_first_frame(process, log, timeout=0)
            process.poll.return_value = 1
            with self.assertRaises(ValueError):
                wait_for_first_frame(process, log, timeout=0)

    def test_tour_codec_requires_the_selected_xcode_to_advertise_hevc(self):
        with patch.object(review.subprocess, 'check_output') as tool:
            self.assertEqual(review.tour_codec('android'), 'h264')
            tool.assert_not_called()
            tool.return_value = 'recordVideo --codec=h264'
            with self.assertRaises(ValueError):
                review.tour_codec('ios')
            tool.return_value = 'recordVideo --codec=h264|hevc'
            self.assertEqual(review.tour_codec('ios'), 'hevc')
            self.assertEqual(tool.call_args.args[0], ['xcrun','simctl','help','io'])

    def test_android_tour_splits_at_theme_boundaries_not_elapsed_time(self):
        import native
        names = review.expected(True)
        plan = review.android_tour_plan(names)
        self.assertEqual([len(x) for x in plan], [10, 10])
        writer = native.Chapters(set(names), Path('.'), 'android', 'unit-only', (720,1616),
                                 chapter_plan=plan)
        # No recorder is invoked by this host-only fixture. Force the old
        # 90-second split to fall immediately before the final scene.
        clock = [writer.wall_zero]
        def start():
            writer.process = Mock()
            writer.process.poll.return_value = None
            writer.current = {'file':f'chapter-{len(writer.parts)+1:03d}.mp4',
                              'scenes':[], 'started':clock[0]-writer.wall_zero}
        def stop():
            writer.current['ended'] = clock[0]-writer.wall_zero
            writer.parts.append(writer.current)
            writer.current = writer.process = None
        with patch.object(native.time, 'monotonic', side_effect=lambda: clock[0]), \
                patch.object(native.time, 'sleep'), patch.object(writer, 'start', side_effect=start), \
                patch.object(writer, 'stop', side_effect=stop):
            for i, key in enumerate(names):
                clock[0] = writer.wall_zero + i*5
                writer.scene(key)
        self.assertEqual([[s['id'] for s in p['scenes']] for p in writer.parts],
                         [list(x) for x in plan])
        parts = [dict(p, frames=len(p['scenes'])*2) for p in writer.parts]
        native.verify_chapter_plan(parts, plan, frames=True)
        fragments = [dict(parts[0]), dict(parts[1],scenes=parts[1]['scenes'][:-1]),
                     dict(parts[1],scenes=parts[1]['scenes'][-1:],frames=2)]
        with self.assertRaises(ValueError):
            native.verify_chapter_plan(fragments, plan, frames=True)
        with self.assertRaises(ValueError):
            native.verify_chapter_plan([parts[0],parts[1] | {'frames':2}], plan, frames=True)
        with self.assertRaises(ValueError):
            native.Chapters(set(names),Path('.'),'android','unit-only',(720,1616),
                            chapter_plan=[names[:-1],names[-1:]])

    def test_android_tour_does_not_silently_split_an_overlong_theme(self):
        import native
        names = review.expected(False)
        writer = native.Chapters(set(names),Path('.'),'android','unit-only',(720,1616),
                                 chapter_plan=review.android_tour_plan(names))
        writer.seen.add(names[0])
        writer.current = {'scenes':[{'id':names[0]}], 'started':0}
        writer.process = Mock(); writer.process.poll.return_value = None
        with patch.object(native.time, 'monotonic', return_value=writer.wall_zero+170), \
                patch.object(writer, 'stop') as stop, self.assertRaisesRegex(ValueError,'theme recording'):
            writer.scene(names[1])
        stop.assert_not_called()

    def test_launch_chapter_receipt_binds_raw_scene_timestamps(self):
        import json
        from tempfile import TemporaryDirectory
        chapters = [dict(file='chapter-001.mp4',scenes=[{'id':'cold','wallOffsetSeconds':0.1}],
                         started=10,ended=12,firstFrame='simctl: Recording started',requested=9,frames=42)]
        raw = {k:v for k,v in chapters[0].items() if k != 'frames'}
        with TemporaryDirectory() as td:
            path = Path(td)/'chapters.json'
            valid = dict(parts=[raw],incomplete=None,failure=None)
            path.write_text(json.dumps(valid))
            sha = review.digest(path)
            review.verify_launch_chapter_receipt(path,sha,chapters)
            for broken in (valid | {'incomplete':raw}, valid | {'failure':'capture failed'},
                           valid | {'parts':[dict(raw, started=10.1)]},
                           valid | {'parts':[{k:v for k,v in raw.items() if k!='requested'}]},
                           valid | {'parts':[dict(raw,scenes=[{'id':'cold','wallOffsetSeconds':0.2}])]}):
                path.write_text(json.dumps(broken))
                with self.assertRaises(ValueError):
                    review.verify_launch_chapter_receipt(path,sha,chapters)
                with self.assertRaises(ValueError):
                    review.verify_launch_chapter_receipt(path,review.digest(path),chapters)

    def test_raw_pts_and_decoder_order_cannot_mask_each_other(self):
        import native
        with self.assertRaises(ValueError):
            native.check_timeline([0,1.083333,1.083333,1.2], 1.3)
        with self.assertRaises(ValueError):
            native.check_timeline([0,1.083333,.151667,1.2], 1.3)
        with self.assertRaises(ValueError):
            native.check_timeline([0,2.124034], 2.2)
        self.assertEqual(native.check_timeline([0,.1,2.1], 2.15), 2)

    def events(self, names):
        def series(us, frame):
            return [[idx,us+d,us+d+5,us+d+10,ms,frame+i,idx]
                    for i,(idx,ms,d) in enumerate(zip([3,0,3,1,0],[-1,280,80,16,-1],
                                                       [0,100,280200,360400,376700]))]
        events = {}
        for i,k in enumerate(review.phases(names)):
            us, n = i*1000000, i*20
            events[k] = dict(pid=3,elapsedUs=us+1000000,loadUs=10,pumpUs=12,tabs=[],
                frameTimingsUs=[[us+j,2 if k.startswith('measure/') else 7,3,15,n+j,2] for j in range(1,11)])
            if k.endswith(('/fold','/refresh')):
                events[k]['gestureFrames'] = [n,n+10]
            if k.endswith('/reverse'):
                events[k].update(tabs=series(us+1,n+1),rapid=series(us+500000,n+6),reverseFrames=[n,n+5,n+10])
        return events

    def test_first_and_warmed_gestures_must_be_complete_and_distinct(self):
        for changed in (True, False):
            names = review.expected(changed)
            keys = review.phases(names)
            self.assertEqual(keys, ['measure/'+k for k in names]+names+['light/large','dark/large'])
            events = self.events(names)
            result = review.compare_passes(events, names)
            self.assertEqual(result['unrecorded']['build'], [2]*3)
            self.assertEqual(result['recorded']['build'], [7]*3)
            for key in ['measure/dark/reverse','light/reverse']:
                for change in [dict(pid=5),dict(elapsedUs=0),dict(tabs=[]),dict(rapid=[]),
                               dict(reverseFrames=[1,1,10]),dict(frameTimingsUs=[])]:
                    with self.assertRaises(ValueError):
                        review.compare_passes(events | {key: events[key] | change}, names)
            del events[keys[0]]
            with self.assertRaises(ValueError):
                review.compare_passes(events, names)

    def test_callback_batch_does_not_define_the_scene(self):
        names = review.expected(True)
        events = self.events(names)
        event = events['measure/light/reverse']
        tail = event['frameTimingsUs'].pop()
        tail[3] = 200000
        events['measure/light/medium']['frameTimingsUs'].insert(0,tail)
        result = review.compare_passes(events,names)['unrecorded']['reversal']['light']
        self.assertEqual(result['tabs']['engine']['span'][1],15)
        self.assertEqual(result['rapid']['engine']['span'][1],200000)
        self.assertEqual(result['rapid']['buildFinishToRasterStartUs'][1],199993)
        self.assertEqual(result['rapid']['lateUs'],[100,200,300])
        self.assertEqual(result['rapid']['downToDownUs'],[280100,80200,16300])

    def test_fold_and_refresh_use_real_frame_bounds_not_receipt_order(self):
        names = review.expected(True)
        events = self.events(names)
        key = 'measure/light/fold'
        frame = events[key]['frameTimingsUs'].pop()
        frame[1:4] = [12,35,100]
        events['measure/light/refresh']['frameTimingsUs'].insert(0,frame)
        result = review.compare_passes(events,names)['unrecorded']['gestures']
        self.assertEqual(result['light/fold']['engine']['count'],10)
        self.assertEqual(result['light/fold']['p95SpanFrame'],dict(frameId=frame[4],vsyncOverheadUs=2,
            buildUs=12,buildFinishToRasterStartUs=51,rasterUs=35,spanUs=100))
        self.assertEqual(result['light/refresh']['engine']['span'],[15,15,15])
        for bad in (None,[],[1,1],events['measure/light/fold']['gestureFrames'],[True,99]):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                changed=events['measure/light/refresh'] | {'gestureFrames':bad}
                review.compare_passes(events | {'measure/light/refresh':changed},names)

    def test_merge_is_visible_only_in_the_burst_and_last_selection_must_win(self):
        names = review.expected(False)
        for lane in ('tabs','rapid'):
            events = self.events(names)
            a,b = events['measure/light/reverse'][lane][-2:]
            a[3],a[5],a[6] = b[3],b[5],b[6]
            if lane == 'rapid':
                row = review.compare_passes(events,names)['unrecorded']['reversal']['light'][lane]
                self.assertEqual(row['superseded'],[3])
                b[6] = a[6] = 1
            with self.assertRaises(ValueError):
                review.compare_passes(events,names)

    def test_overlapping_early_out_of_range_and_unobserved_contacts_are_rejected(self):
        names = review.expected(True)
        for lane in ('tabs','rapid'):
            for column,bad in [(1,0),(2,0),(3,0),(5,0),(6,2),(1,-1)]:
                events = self.events(names)
                taps = events['dark/reverse'][lane]
                taps[2][column] = taps[1][1]+279999 if bad == -1 else bad
                with self.assertRaises(ValueError):
                    review.compare_passes(events,names)

    def test_fixture_reports_both_phases_and_full_derived_metrics(self):
        for changed in (False, True):
            scenes = review.expected(changed)
            self.assertEqual(len(scenes), 20 if changed else 18)
            self.assertEqual(len(scenes), len(set(scenes)))
        samples = {'a': {'frameTimingsUs': [[1, 1500, 2000, 4000], [2, 17000, 3000, 20000]]}}
        self.assertEqual(review.summarize(samples)['overBudget'], {'16667': 1, '8333': 1})
        with self.assertRaises(ValueError):
            review.summarize({'a': {'frameTimingsUs': []}})


if __name__ == '__main__':
    unittest.main()
