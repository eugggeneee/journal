"""Record real display pixels around exact-release app integration callbacks.

The fixture mixes real taps/drags and direct fixture state/route setup. It is not
an interactive UI automation of every possible action or a signed installer.
"""
import argparse
from datetime import datetime, timezone
import hashlib
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import math
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import threading
from tempfile import TemporaryFile
import time

SCRIPTS = Path(__file__).resolve().parents[1] / 'screenshots'
sys.path.insert(0, str(SCRIPTS))
from app_capture import scenes, digest  # noqa: E402
from app_prepare import capture_clock, capture_artwork_args  # noqa: E402
from app_release import identify, latest, SHA  # noqa: E402
from video_profiles import profile as select_profile, artifact_prefix, require_compatible


def require(ok, message):
    if not ok:
        raise ValueError(message)


def read(*cmd, cwd=None, timeout=30):
    return subprocess.check_output(cmd, cwd=cwd, timeout=timeout, text=True).strip()


def dump(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + '\n')


def exact_replace(source, old, new):
    require(source.count(old) == 1, 'Unknown tagged fixture structure: ' + old)
    return source.replace(old, new)


def video_binding(source):
    from capture_input import native_input
    return native_input(source, fully_live=True)


def historical_countdown(source, app):
    """Use the exact original stable folded label, not a modern beta caption."""
    marker="find.text('1:01 ч:мин до начала')"
    if marker not in source:
        return source
    card=(app/'lib/ui/home/day_card.dart').read_text()
    if "'$hours:$minuteDigits мин'" in card:
        return exact_replace(source,marker,"find.text('1:01 мин до начала')")
    return source


def instrument(source, theme, app=None):
    require(theme in ('light', 'dark'), 'Invalid theme')
    source=video_binding(source)
    if app is not None:
        source=historical_countdown(source,app)
    source = exact_replace(source, "for (final brightness in ['light','dark']) {",
                           f"for (final brightness in ['{theme}']) {{")
    source = exact_replace(source, 'await tester.pumpAndSettle(const Duration(milliseconds: 100));',
                           'await tester.pumpAndSettle(const Duration(milliseconds: 16));')
    source = exact_replace(source, 'final response = await request.close().timeout(const Duration(seconds: 30));',
                           'final response = await request.close().timeout(const Duration(seconds: 150));')
    source = exact_replace(source, 'expect(response.statusCode, 204, reason: name);',
                           'expect(response.statusCode, 204, reason: name);\n'
                           '      await Future<void>.delayed(const Duration(milliseconds: 850));')
    # The historical stable fixture has no phone week view and no restoring
    # consumer for priorTab. Remove only demonstrably unused test scaffolding.
    week_import="import 'package:journal/ui/schedule/week_view.dart';\n"
    if week_import in source and not re.search(r'\bWeekView\b',source):
        source=exact_replace(source,week_import,'')
    prior='      final priorTab = tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;\n'
    if prior in source and len(re.findall(r'\bpriorTab\b',source))==1:
        source=exact_replace(source,prior,'')
    return source


def instrument_landscape(source, app, platform, theme):
    from wide_fixture import extend
    require(theme in ('light','dark'),'Invalid theme')
    source=video_binding(extend(source,app,platform))
    pair="('light', 1)" if theme=='light' else "('dark', 2)"
    source=exact_replace(source,"for (final (mode, theme) in [('light', 1), ('dark', 2)]) {",f"for (final (mode, theme) in [{pair}]) {{")
    source=exact_replace(source,'await tester.pumpAndSettle(const Duration(milliseconds: 100));',
                         'await tester.pumpAndSettle(const Duration(milliseconds: 16));')
    if platform=='ios':
        source=exact_replace(source,"Duration(seconds: name == 'orientation-probe' ? 285 : 150)",
                             "Duration(seconds: name == 'orientation-probe' ? 420 : 150)")
    source=exact_replace(source,"expect(response.statusCode, 204, reason: '$mode/$name');",
                         "expect(response.statusCode, 204, reason: '$mode/$name');\n"
                         '      await Future<void>.delayed(const Duration(milliseconds: 850));')
    return source


def plan(channel, tag, expect, recipe, platform, theme, runner, profile="phone-portrait"):
    select_profile(platform,profile)
    require(platform in ('ios', 'android') and theme in ('light', 'dark'), 'Invalid capture profile')
    require(runner in ('macos-15','macos-26-intel') and SHA.fullmatch(recipe), 'Invalid recipe/runner')
    require(not expect or tag, 'Expected SHA requires exact tag')
    meta = identify(channel, tag or latest(channel), expect)
    require_compatible(meta['sha'],platform,profile)
    identity = {**meta, 'recipe': recipe, 'platform': platform, 'theme': theme, 'profile':profile,
                'runner': runner if platform == 'ios' else 'ubuntu-latest',
                'schema': 'journal-native-video-v1'}
    identity['key'] = hashlib.sha256(json.dumps(identity, sort_keys=True).encode()).hexdigest()
    return identity


def reusable(identity, run_id, get=None):
    """Only reuse a complete earlier run from this repository and exact recipe."""
    if not run_id:
        return None
    require(re.fullmatch(r'[1-9]\d*',run_id), 'Invalid previous run ID')
    if get is None:
        from app_release import api as get
    run=get(f'actions/runs/{run_id}')
    require(str(run['id'])==run_id and run['status']=='completed' and run['conclusion']=='success' and
            run['event']=='workflow_dispatch' and run['path']=='.github/workflows/native-video.yml' and
            run['head_sha']==identity['recipe'], 'Previous run is not an exact successful video recipe')
    result=get(f'actions/runs/{run_id}/artifacts?per_page=100')
    require(result['total_count']==len(result['artifacts']), 'Incomplete artifact list')
    prefix=artifact_prefix(identity)
    valid=[]
    for artifact in result['artifacts']:
        m=re.fullmatch(re.escape(prefix)+r'([1-9]\d*)',artifact['name'])
        if m and not artifact['expired']:
            attempt=int(m[1]); aid=artifact['id']
            require(attempt<=run['run_attempt'] and isinstance(aid,int) and aid>0 and
                    re.fullmatch(r'sha256:[a-f0-9]{64}',artifact.get('digest') or ''), 'Malformed artifact receipt')
            valid.append((attempt,aid))
    require(valid and len({a for a,_ in valid})==len(valid), 'No unique, live, exact video artifact')
    attempt,aid=max(valid)
    return {'run':run_id,'id':str(aid),'attempt':str(attempt)}


def check_timeline(frames, duration):
    require(len(frames) >= 2 and math.isfinite(duration) and duration > 0 and
            all(math.isfinite(f) for f in frames), 'No usable video frames')
    gaps = [b-a for a,b in zip(frames, frames[1:])]
    require(min(gaps) > 0 and frames[0] >= -0.01 and frames[-1] <= duration+0.1,
            'Non-monotonic/out-of-range frame timestamps')
    require(max(gaps) <= 2 and duration - frames[-1] <= 2 and frames[0] <= 2,
            'Native video contains an excessive timing gap')
    return max(gaps)


def probe(path, size, rotation=0, *, platform=None, codec='h264', rejection=None):
    """Use actual decoded container timing, never a nominal encoder FPS."""
    command = ('ffprobe','-v','error','-show_streams','-show_format',
               '-show_frames','-show_entries',
               'stream=codec_type,codec_name,codec_tag_string,width,height:stream_tags=handler_name:stream_side_data=rotation:format=duration:frame=pts_time,best_effort_timestamp_time',
               '-of','json',str(path))
    if rejection is None:
        info = json.loads(read(*command, timeout=180))
    else:
        require(platform == 'ios' and rotation == 0, 'Rejected diagnostics require untouched iOS portrait media')
        # Preserve the exact stdout bytes of this validating invocation, not
        # a reconstructed or rounded presentation of the timestamp columns.
        probe_bytes = subprocess.check_output(command, timeout=180)
        info = json.loads(probe_bytes)
    streams = info.get('streams', [])
    videos = [s for s in streams if s.get('codec_type') == 'video']
    metadata = [s for s in streams if s.get('codec_type') != 'video']
    require(len(videos) == 1 and (not metadata or (platform == 'android' and len(metadata) == 2
            and all(s.get('codec_type') == 'data' and s.get('codec_tag_string') == 'mett'
                    and s.get('tags', {}).get('handler_name') == 'MetadHandle' for s in metadata))),
            'Unexpected audio or stream')
    st = videos[0]
    rotations=[int(x['rotation']) for x in st.get('side_data_list',[]) if 'rotation' in x]
    require(len(rotations)<=1 and (rotations[0] if rotations else 0)==rotation and rotation in (-90,0,90), 'Unexpected native playback rotation')
    encoded=(st.get('width'),st.get('height'))
    require(codec == 'h264' or (platform == 'ios' and codec == 'hevc'), 'Invalid platform codec')
    require(st.get('codec_name') == codec and (encoded[::-1] if rotation else encoded) == size,
            'Wrong video encoding or full display geometry')
    frames = [float(f['best_effort_timestamp_time']) for f in info.get('frames', [])]
    duration = float(info['format']['duration'])
    # Presentation order from the decoder. B frames make packet order unsuitable.
    # best_effort can substitute DTS, hiding an original duplicate PTS.
    raw = [float(f['pts_time']) for f in info['frames']]
    if rejection is None:
        max_gap = max(check_timeline(raw, duration), check_timeline(frames, duration))
    else:
        from timeline_rejection import describe, retain
        series = (('raw pts_time', raw), ('decoded best_effort_timestamp_time', frames))
        gaps = []
        for label, timestamps in series:
            try:
                gaps.append(check_timeline(timestamps, duration))
            except ValueError as exc:
                summary = {'failedSeries':label,
                           'rawPTS':describe(raw,duration), 'decodedPTS':describe(frames,duration)}
                reason = f'{exc} ({label})'
                print('Rejected native timing: '+json.dumps(summary, sort_keys=True, allow_nan=False), flush=True)
                try:
                    retain(path, probe_bytes, summary, reason, rejection)
                except Exception as diagnostic_error:
                    # No diagnostic write failure may turn the rejected
                    # capture into success or hide the original timing gate.
                    print('Could not retain rejected native evidence: '+repr(diagnostic_error), flush=True)
                raise ValueError(reason) from exc
        max_gap = max(gaps)
    if metadata:
        from winscope import verify
        verify(path, frames)
    decoded = subprocess.run(['ffmpeg','-hide_banner','-nostats','-xerror','-i',str(path),
              '-vf','blackdetect=d=2:pix_th=0.05:pic_th=0.99','-an','-f','null','-'],
              text=True, capture_output=True, timeout=240, check=True)
    require('black_start:' not in decoded.stderr, 'Detected blank section')
    return {'width':size[0], 'height':size[1], 'encodedWidth':encoded[0], 'encodedHeight':encoded[1],
            'rotationDegrees':rotation, 'durationSeconds':duration,
            'frames':len(frames), 'measuredFps':round(len(frames)/duration,3),
            'maxInterframeSeconds':round(max_gap,6), 'sha256':digest(path), 'bytes':path.stat().st_size}


def wait_for_first_frame(process, log, timeout=30):
    # Xcode 12.3 release notes: simctl emits this on stderr once it has
    # enqueued the first frame. Popen returning cannot prove that.
    end = time.monotonic() + timeout
    while True:
        require(process.poll() is None, 'Simulator recorder exited before first frame')
        size = os.fstat(log.fileno()).st_size
        if b'Recording started' in os.pread(log.fileno(), 65536, max(0, size - 65536)):
            # Timestamp the observed first-frame notification itself, not
            # process creation or an estimated sleep before native recording.
            return time.monotonic()
        if time.monotonic() >= end:
            raise TimeoutError('No simctl first frame notification')
        time.sleep(.025)


def verify_chapter_plan(parts, plan, *, frames=False):
    require([[s['id'] for s in part['scenes']] for part in parts] == [list(group) for group in plan],
            'Unexpected planned chapter coverage')
    if frames:
        require(all(part['frames'] >= max(3, len(group)) for part, group in zip(parts, plan)),
                'Planned chapter has too few native frames')


class Chapters:
    """Native capture begins at first settled callback; no artificial interpolated frames."""
    def __init__(self, expected, out, platform, device, size, *, wait_ios=False, chapter_plan=None):
        self.chapter_plan = tuple(tuple(group) for group in chapter_plan) if chapter_plan is not None else None
        self.planned_order = tuple(key for group in self.chapter_plan for key in group) if self.chapter_plan is not None else ()
        if self.chapter_plan is not None:
            require(self.chapter_plan and all(len(group) >= 2 for group in self.chapter_plan) and
                    len(self.planned_order) == len(expected) and set(self.planned_order) == expected,
                    'Invalid explicit chapter plan')
        self.wait_ios = wait_ios
        self.codec = 'h264'
        self.expected, self.out, self.platform, self.device, self.size = expected, out, platform, device, size
        self.seen, self.parts = set(), []
        self.process, self.current = None, None
        self.failure = None
        self.orientation = None
        self.rejection = None
        self.dynamic_target_seconds = 90
        self.dynamic_ceiling_seconds = None
        self.wall_zero = time.monotonic()

    def shorten_ios_portrait_chapters(self):
        # A long native portrait recording actually produced duplicate raw PTS
        # around 57s. Rotate only at existing settled callbacks before that
        # duration, rather than altering the native timestamps or frame data.
        require(self.platform == 'ios' and self.size == (1206,2622)
                and self.chapter_plan is None and not self.seen and not self.parts
                and self.process is None and self.current is None,
                'Short chapters require a fresh native iPhone portrait tour')
        self.dynamic_target_seconds = 30
        self.dynamic_ceiling_seconds = 45

    def start(self):
        name = f'chapter-{len(self.parts)+1:03d}.mp4'
        self.current = {'file':name,'scenes':[],'started':time.monotonic()-self.wall_zero}
        local = self.out / name
        if self.platform == 'ios':
            cmd = ['xcrun','simctl','io',self.device,'recordVideo','--codec='+self.codec,str(local)]
        else:
            self.remote = '/data/local/tmp/journal-video-' + name
            # Use a unique process in a newly provisioned disposable AVD.
            cmd = ['adb','-s',self.device,'shell','screenrecord','--size',f'{self.size[0]}x{self.size[1]}',
                   '--bit-rate','12000000','--time-limit','180',self.remote]
        if self.platform == 'ios' and self.wait_ios:
            try:
                # A regular temporary log file, never an unread PIPE: native
                # recorder stderr cannot block on a full pipe during a chapter.
                with TemporaryFile() as log:
                    self.process = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=log)
                    first_frame = wait_for_first_frame(self.process, log)
                self.current['requested'] = self.current['started']
                self.current['started'] = first_frame - self.wall_zero
                self.current['firstFrame'] = 'simctl: Recording started'
                require(self.current['requested'] <= self.current['started'], 'Invalid first frame clock')
            except BaseException:
                # Do not keep an empty or unobserved chapter after a failed
                # first-frame handshake. Reap only the exact child we started.
                process, self.process = self.process, None
                self.current = None
                if process is not None:
                    try:
                        if process.poll() is None:
                            try:
                                process.send_signal(signal.SIGINT)
                            except ProcessLookupError:
                                pass
                            try:
                                process.wait(timeout=20)
                            except subprocess.TimeoutExpired:
                                pass
                    finally:
                        if process.poll() is None:
                            process.kill()
                            process.wait(timeout=10)
                raise
            print('First frame enqueued after',
                  round(self.current['started'] - self.current['requested'], 3), 's', flush=True)
        else:
            self.process = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            time.sleep(1.0)
        require(self.process.poll() is None,'Native recorder did not start')

    def stop(self):
        if self.process is None:
            return
        p, self.process = self.process, None
        self.current['ended'] = time.monotonic()-self.wall_zero
        require(p.poll() is None,'Native recorder exited before controlled stop')
        try:
            if self.platform == 'ios':
                p.send_signal(signal.SIGINT)
            else:
                adb = ['adb','-s',self.device]
                # New isolated AVD; assert one screenrecord before stop.
                pid = read(*adb,'shell','pidof','screenrecord')
                require(re.fullmatch(r'\d+',pid),'Ambiguous native screenrecord process')
                read(*adb,'shell','kill','-INT',pid)
            status = p.wait(timeout=20)
            require(status in (0, -signal.SIGINT, 130),f'Native recorder failed: {status}')
            if self.platform == 'android':
                read(*adb,'pull',self.remote,str(self.out/self.current['file']),timeout=90)
                read(*adb,'shell','rm',self.remote)
        finally:
            if p.poll() is None:
                p.kill()
                p.wait(timeout=10)
        self.parts.append(self.current)
        self.current = None

    def mark(self, key):
        self.current['scenes'].append({'id':key,'wallOffsetSeconds':round(
            time.monotonic()-self.wall_zero-self.current['started'],3)})

    def scene(self, key):
        require(key in self.expected and key not in self.seen, 'Unknown or duplicate scene: '+key)
        if self.chapter_plan is not None:
            require(key == self.planned_order[len(self.seen)], 'Unexpected planned scene order')
        if self.process is not None:
            require(self.process.poll() is None,'Native recorder exited during scene')
            elapsed = time.monotonic()-self.wall_zero-self.current['started']
            if self.chapter_plan is not None:
                # Explicit theme tours must not start a new movie after the
                # final gesture. Fail if the host cannot finish the theme
                # safely inside screenrecord's existing 180-second limit.
                require(elapsed < 165, 'Native theme recording exceeded safe chapter duration')
            else:
                if self.dynamic_ceiling_seconds is not None:
                    require(elapsed < self.dynamic_ceiling_seconds,
                            'Native iPhone portrait chapter exceeded the bounded settled-callback duration')
                if elapsed >= self.dynamic_target_seconds:
                    self.stop()
        if self.process is None:
            self.start()
        self.mark(key)
        self.seen.add(key)
        planned_end = self.chapter_plan is not None and key == self.chapter_plan[len(self.parts)][-1]
        if planned_end or self.seen == self.expected:
            time.sleep(1.2)
            self.stop()

    def finish(self):
        require(self.failure is None and self.process is None and self.seen == self.expected,
                'Incomplete native recording or scene coverage')
        for part in self.parts:
            path=self.out/part['file']
            if self.orientation is not None:
                from video_orientation import normalize
                part.update(normalize(path,self.orientation))
            options = {'platform':self.platform, 'codec':self.codec}
            if self.rejection is not None:
                require(self.platform == 'ios' and self.orientation is None,
                        'Only untouched portrait media can be retained as original rejected evidence')
                options['rejection'] = {**self.rejection, 'chapter':part}
            part.update(probe(path,self.size,part.get('rotationDegrees',0),**options))
            offsets = [scene['wallOffsetSeconds'] for scene in part['scenes']]
            require(all(0 <= offset <= part['durationSeconds']+1.5 for offset in offsets),
                    f"Scene timestamp not inside native chapter {part['file']}: "
                    f"last={max(offsets, default=-1):.3f}s, media={part['durationSeconds']:.3f}s, "
                    f"wall={part['ended']-part['started']:.3f}s, "
                    f"startup={part['started']-part.get('requested', part['started']):.3f}s")
        if self.chapter_plan is not None:
            verify_chapter_plan(self.parts, self.chapter_plan, frames=True)
        return self.parts

    def abort(self):
        try:
            self.stop()
        except (ValueError, OSError, subprocess.SubprocessError):
            pass


def capture(app, out, identity):
    from video_manifest import validate_identity
    validate_identity(identity, identity['key'])
    require(os.getenv('GITHUB_ACTIONS') == 'true' and os.getenv('RUNNER_ENVIRONMENT') == 'github-hosted',
            'Only disposable hosted simulator/emulator is allowed')
    require(read('git','rev-parse','HEAD',cwd=app) == identity['sha'] and
            read('git','rev-parse','HEAD',cwd=SCRIPTS) == identity['recipe'], 'Wrong source or recipe')
    require(not out.exists(), 'Refusing to overwrite an existing capture')
    out.mkdir(parents=True)
    platform,theme,selected=identity['platform'],identity['theme'],identity['profile']
    spec=select_profile(platform,selected)
    wide=spec['orientation']=='landscape';tablet=selected=='tablet-landscape'
    model=spec['model'];size=spec['encodedFramebuffer'];native_size=spec['nativeFramebuffer']
    base_harness=app/'integration_test/journal_screens_test.dart'
    if wide:
        base_harness.write_text(instrument(base_harness.read_text(),theme,app))
        from wide_fixture import ids
        harness=app/'integration_test/journal_landscape_test.dart'
        harness.write_text(instrument_landscape((SCRIPTS/'landscape.dart.in').read_text(),app,platform,theme))
        expected={theme+'/'+scene for scene in ids(app)}
    else:
        harness=base_harness
        harness.write_text(instrument(harness.read_text(),theme,app))
        expected={theme+'/'+scene for scene in scenes(app)}
    require(expected and all(re.fullmatch(r'(light|dark)/[A-Za-z0-9-]+',s) for s in expected),'Invalid scene registry')
    if platform=='ios':
        from record import create_device
        from app_ios_evidence import observe
        if wide:
            import plistlib
            from frame_orientation import NativeFrame
            from rotate_device import prepare_rotation
            if tablet: prepare_rotation()
            config=app/'ios/Runner/Info.plist'
            preferences=plistlib.loads(config.read_bytes())
            for key in ('UISupportedInterfaceOrientations','UISupportedInterfaceOrientations~ipad'):
                directions=preferences.setdefault(key,[])
                if 'UIInterfaceOrientationLandscapeRight' not in directions:
                    directions.append('UIInterfaceOrientationLandscapeRight')
            preferences['UIRequiresFullScreen']=True
            config.write_bytes(plistlib.dumps(preferences))
            orientation=NativeFrame(native_size,verify_display_edges=tablet)
        device,device_meta=create_device(model)
    else:
        from android_app import ensure_focus,view_metrics,display_settings,parse_device,wide_settings,wide_metrics,PACKAGE
        devices=[line.split()[0] for line in read('adb','devices').splitlines() if line.strip().endswith('device')]
        require(len(devices)==1 and re.fullmatch(r'emulator-\d+',devices[0]),'Wrong disposable AVD')
        device=devices[0];adb=['adb','-s',device];shell=lambda *args:read(*adb,'shell',*args)
        avd='Journal_PixelTablet_AppScreens' if tablet else 'Journal_Pixel10_AppScreens'
        require(shell('getprop','ro.boot.qemu.avd_name')==avd and shell('getprop','ro.build.version.sdk')=='36', 'Unexpected AVD identity')
        roots=[Path(os.environ['ANDROID_USER_HOME']),Path.home()/'.android']
        if os.getenv('ANDROID_AVD_HOME'):roots.append(Path(os.environ['ANDROID_AVD_HOME']))
        configurations={p.resolve() for r in roots for p in r.rglob(f'{avd}.avd/config.ini')}
        require(len(configurations)==1,'Ambiguous Android AVD hardware configuration')
        config=configurations.pop().read_bytes()
        parse_device(config.decode(),avd,read(*adb,'emu','avd','name'),shell('wm','size'),
                     shell('getprop','ro.build.version.sdk'),shell('getprop','ro.build.fingerprint'),tablet=tablet)
        shell('settings','put','system','system_locales','ru-BY')
        for scale in ('window_animation_scale','transition_animation_scale','animator_duration_scale'):
            shell('settings','put','global',scale,'1.0')
        shell('settings','put','global','sysui_demo_allowed','1')
        for args in [('enter',),('clock','-e','hhmm','1110'),('battery','-e','level','100','-e','plugged','false')]:
            shell('am','broadcast','-a','com.android.systemui.demo','-e','command',*args)
        shell('wm','user-rotation','lock','1' if wide and not tablet else '0')
        shell('wm','density','320' if wide else '400')
        settings=wide_settings(shell('wm','density'),tablet) if wide else display_settings(shell('wm','density'))
        device_meta={'model':model,'environment':'Android Emulator','api':'36',
                     'fingerprint':shell('getprop','ro.build.fingerprint'),'displaySize':settings,
                     'configSHA256':hashlib.sha256(config).hexdigest()}
    device_meta.update(profile=selected,orientation=spec['orientation'],nativeFramebuffer=list(native_size),
                       videoFramebuffer=list(size))
    started_utc=datetime.now(timezone.utc).isoformat()
    writer=Chapters(expected,out,platform,device,size,wait_ios=platform=='ios')
    if platform == 'ios' and selected == 'phone-portrait':
        writer.shorten_ios_portrait_chapters()
        # This separate directory is never a completed video artifact.
        writer.rejection = {'directory':out.parent/'video-rejected', 'identity':identity,
                            'run':os.environ['GITHUB_RUN_ID'], 'attempt':os.environ['GITHUB_RUN_ATTEMPT']}
    os.environ.update(TAG=identity['tag'],SOURCE_SHA=identity['sha'],RECIPE_SHA=identity['recipe'])
    os.environ['JOURNAL_APP_DEVICE_RECEIPT']=str(out/'installed.json')
    installed={}
    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            try:
                key=self.path.removeprefix('/')
                if platform=='ios':
                    observe(device,app)
                    if wide:
                        orientation.confirm_view(self.headers.get('x-journal-view'))
                        if key==theme+'/orientation-probe':
                            require(writer.orientation is None and not writer.seen,'Late/repeated native orientation calibration')
                            from video_orientation import calibrate
                            writer.orientation=calibrate(device,native_size,out,ipad=tablet)
                            device_meta['videoOrientation']=writer.orientation
                            self.send_response(204);self.end_headers();return
                        require(writer.orientation is not None,'Missing native video orientation calibration')
                else:
                    ensure_focus(shell)
                    metrics=wide_metrics(self.headers,native_size) if wide else view_metrics(self.headers.get('x-journal-native-view'), self.headers.get('x-journal-native-dpr'))
                    require('flutterView' not in device_meta or device_meta['flutterView']==metrics,'Flutter viewport changed')
                    device_meta['flutterView']=metrics
                    if not installed:
                        base=shell('pm','path',PACKAGE)
                        require(re.fullmatch(r'package:/data/app/[\w./=+~-]+/base\.apk',base),'Unknown installed app')
                        installed['installedSHA256']=shell('sha256sum',base.removeprefix('package:')).split()[0]
                writer.scene(key)
                self.send_response(204)
                self.end_headers()
            except (ValueError,OSError,subprocess.SubprocessError) as exc:
                writer.failure=str(exc)
                self.send_error(500,'Native recording failed')
    server=HTTPServer(('127.0.0.1',8765),Handler)
    threading.Thread(target=server.serve_forever,daemon=True).start()
    try:
        if platform=='android':
            read(*adb,'reverse','tcp:8765','tcp:8765')
        cmd=['flutter','test','--no-pub','-d',device,'--reporter','expanded',
             '--dart-define=JOURNAL_VERSION='+identity['tag'][1:],
             '--dart-define=JOURNAL_CLOCK='+capture_clock(app),*capture_artwork_args(app),
             str(harness.relative_to(app))]
        if platform=='ios':
            from ios_capture_supervisor import guarded_capture
            guarded_capture(cmd,app,out.parent/'capture.log',device,pristine=lambda:not writer.seen and writer.orientation is None,
                            total_timeout=7200)
        else:
            subprocess.run(cmd,cwd=app,timeout=4200,check=True)
            require(installed.get('installedSHA256')==digest(app/'build/app/outputs/flutter-apk/app-debug.apk'),
                    'Built debug APK did not match installed APK')
            dump(out/'installed.json',installed)
        parts=writer.finish()
        proof={'identity':identity,'run':os.environ['GITHUB_RUN_ID'],'attempt':os.environ['GITHUB_RUN_ATTEMPT'],
               'fixtureSHA256':digest(harness),'baseFixtureSHA256':digest(base_harness),'lockSHA256':digest(app/'pubspec.lock'),
               'sourceLockSHA256':hashlib.sha256(subprocess.check_output(['git','show','HEAD:pubspec.lock'],cwd=app)).hexdigest(),
               'installedSHA256':digest(out/'installed.json'),'device':device_meta,'sceneCount':len(expected),
               'startedUtc':started_utc,'finishedUtc':datetime.now(timezone.utc).isoformat(),
               'expectedScenes':sorted(expected),'chapters':parts,
               'limits':'Native instrumented integration test, not signed APK/IPA; starts at first settled scene; '
                        'timestamps are host monotonic offsets, not frame-accurate edit marks; '
                        'split chapters have real gaps; mixed tap/drag and direct fixture setup.'}
        dump(out/'manifest.json.tmp',proof)
        (out/'manifest.json.tmp').rename(out/'manifest.json')
    finally:
        server.shutdown(); server.server_close(); writer.abort()
        if platform=='ios':
            for action in ('shutdown','delete'):
                subprocess.run(['xcrun','simctl',action,device],check=False,timeout=90)
        else:
            subprocess.run([*adb,'reverse','--remove','tcp:8765'],check=False,timeout=20)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    sub=p.add_subparsers(dest='command',required=True)
    v=sub.add_parser('plan')
    for key in ('channel','tag','sha','recipe','platform','theme','runner','profile'):
        v.add_argument('--'+key,required=True)
    v.add_argument('--out',type=Path,required=True)
    v.add_argument('--resume-run',default='')
    c=sub.add_parser('capture'); c.add_argument('--app',type=Path,required=True); c.add_argument('--out',type=Path,required=True); c.add_argument('--plan',type=Path,required=True)
    args=p.parse_args()
    if args.command=='plan':
        identity=plan(args.channel,args.tag,args.sha,args.recipe,args.platform,args.theme,args.runner,args.profile)
        reuse=reusable(identity,args.resume_run)
        dump(args.out,identity)
        with open(os.environ['GITHUB_OUTPUT'],'a') as f:
            for key in ('tag','sha','recipe','key','runner'):
                f.write(f'{key}={identity[key]}\n')
            for k in ('id','run','attempt'):
                f.write(f'reuse_{k}={reuse[k] if reuse else ""}\n')
    else:
        capture(args.app.resolve(),args.out.resolve(),json.loads(args.plan.read_text()))

if __name__=='__main__': main()
