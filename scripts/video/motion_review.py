"""Read-only PR evidence. Native debug integration tests on disposable hosted phones."""
import argparse
from contextlib import ExitStack
import json
import math
import os
from pathlib import Path
import plistlib
import re
import time
from queue import Empty, Queue
import subprocess
import sys
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

from native import Chapters, capture_artwork_args, capture_clock, digest, dump, read, require, select_profile, video_binding, probe, verify_chapter_plan

from launch_clock import AndroidLaunch, verify_launch, READY, seconds_on_avd, clock_receipt
from window_capture import AppleReview, verify_window, READY as WINDOW_READY, TARGET as IOS_TYPE, RUNTIME as IOS_RUNTIME
import ios_motion_host
import android_motion_image

HERE = Path(__file__).resolve().parent
TARGET = 'integration_test/journal_screens_test.dart'


def expected(changed):
    names = ['welcome', 'intro', 'home', 'fold', 'refresh', 'reverse']
    if changed:
        names.append('medium')
    names.extend(['sheet', 'journal-2', 'journal-3'])
    return [theme + '/' + name for theme in ['light', 'dark'] for name in names]


def ios_motion_steps(changed):
    """Exact iOS report-only markers. Missing transport is not a successful tour."""
    steps = []
    def add(name):
        steps.append(name)
    def settle(name):
        add(name+'/pump')
        add(name+'/settle')
    for phase in ('measure','recorded'):
        for theme in ('light','dark'):
            route = phase+'/'+theme
            for name in ('fixture','welcome/root','intro','home','fold','refresh/gesture','reverse/gesture'):
                add(route+'/'+name)
            add(route+'/settings/tap')
            settle(route+'/settings')
            for index in range(2):
                link = route+f'/settings/link-{index}'
                add(link+'/ensure-visible')
                settle(link+'/visible')
                add(link+'/tap')
                settle(link+'/open')
            if changed:
                add(route+'/sheet/handle-tap')
                settle(route+'/sheet/medium')
                add(route+'/sheet/expand-drag')
                settle(route+'/sheet/max')
            add(route+'/sheet/drag')
            settle(route+'/sheet/dragged')
            add(route+'/sheet/pop')
            settle(route+'/sheet/closed')
            for index in range(2):
                add(route+f'/settings/pop-{index}')
                settle(route+f'/settings/return-{index}')
            add(route+'/journal-2')
            add(route+'/journal-3')
            if theme == 'dark':
                add(route+'/detach')
    for theme in ('light','dark'):
        add('large/'+theme+'/seed')
        add('large/'+theme+'/load-and-render')
        add('large/'+theme+'/detach')
    return tuple(steps)


def android_tour_plan(sequence):
    groups = tuple(tuple(name for name in sequence if name.startswith(theme+'/')) for theme in ('light','dark'))
    require(tuple(sequence) == tuple(key for group in groups for key in group) and all(len(g) >= 2 for g in groups),
            'Invalid theme tour plan')
    return groups


def distribution(samples):
    ordered = sorted(samples)
    require(ordered and all(type(x) is int and x >= 0 for x in ordered), 'Missing engine frame data')
    return [ordered[math.ceil(p * len(ordered)) - 1] for p in (.50, .95, .99)]


def summarize(events):
    frames = [f for e in events.values() for f in e['frameTimingsUs']]
    require(all(len(f) in (4,6) and all(type(x) is int for x in f) for f in frames), 'Bad engine frame data')
    return dict(count=len(frames), unit='microseconds', quantiles=[50, 95, 99],
                build=distribution(f[1] for f in frames), raster=distribution(f[2] for f in frames),
                span=distribution(f[3] for f in frames),
                overBudget={str(us): sum(max(f[1], f[2]) > us for f in frames) for us in (16667, 8333)})


def install_harness(app):
    target = app / TARGET
    require(target.is_file() and not (target.parent / 'fixture.dart').exists(), 'Expected a fresh test checkout')
    (app / LAUNCH).write_bytes((HERE / 'motion_review_launch.dart.in').read_bytes())
    target.rename(target.parent / 'fixture.dart')
    target.write_text(video_binding((HERE / 'motion_review.dart.in').read_text()))


LAUNCH = 'integration_test/launch.dart'
PACKAGE_ID = 'eugggeneee.journal'
MAIN = 'android.intent.action.MAIN'
LAUNCHER = 'android.intent.category.LAUNCHER'


def launcher_command(adb, shell_read=read):
    """Use the one enabled launcher alias reported by Android itself.

    Journal's icon aliases deliberately omit CATEGORY_DEFAULT. An implicit
    am start may reject that MAIN/LAUNCHER intent even after a valid install.
    Query with flags 0, then launch that exact public component, not an
    assumed MainActivity or a different installed package.
    """
    result = shell_read(*adb, 'shell', 'cmd', 'package', 'query-activities',
                        '--components', '--query-flags', '0', '--user', 'current',
                        '-a', MAIN, '-c', LAUNCHER, '-p', PACKAGE_ID)
    rows = result.splitlines()
    alias = re.compile(re.escape(PACKAGE_ID) + r'/(?:' + re.escape(PACKAGE_ID) + r')?\.Icon_[A-Za-z0-9_]+')
    require(len(rows) == 1 and alias.fullmatch(rows[0].strip()),
            f'Expected exactly one enabled Journal launcher alias, got {result!r}')
    component = rows[0].strip()
    return [*adb, 'shell', 'am', 'start', '-W', '-a', MAIN, '-c', LAUNCHER,
            '-f', '0x10200000', '-n', component]


def launch_status(command, timeout):
    """Keep the host's actual error output; never count a failed launch."""
    result = subprocess.run(command, capture_output=True, text=True, timeout=timeout)
    if result.returncode:
        raise RuntimeError(f'Native launch exit {result.returncode}: {result.stdout} {result.stderr}')
    return result.stdout.strip()


SETTINGS = 'com.android.settings'


def focus_matches(rows, package):
    return bool(rows) and all(re.search(r'(?:^|[\s{])'+re.escape(package)+r'/[^\s}]+', row)
                              and 'Not Responding' not in row for row in rows)


def foreground(adb, package, timeout=4):
    end = time.monotonic() + timeout
    while True:
        raw = read(*adb, 'shell', 'dumpsys', 'window', 'displays', timeout=8)
        rows = [s.strip() for s in raw.splitlines() if 'mCurrentFocus=' in s]
        require(not any('Application Not Responding' in row for row in rows), f'ANR in foreground: {rows}')
        if focus_matches(rows, package):
            return rows
        require(time.monotonic() < end, f'Expected foreground {package}, observed {rows}')
        time.sleep(.15)


def diagnostics(adb, out):
    try:
        (out/'host-cpu-pressure.log').write_bytes(Path('/proc/pressure/cpu').read_bytes())
    except OSError as exc:
        print('Host CPU pressure unavailable:', exc, flush=True)
    # Fresh, dedicated AVD only. Filter to lifecycle, focus and ANR, never dump a user's log.
    for name, cmd, match in [
        ('window', ['dumpsys', 'window', 'displays'], r'mCurrentFocus|mFocusedApp'),
        ('tasks', ['dumpsys', 'activity', 'activities'], r'ResumedActivity|mLastPausedActivity|mFocusedApp'),
        ('events', ['logcat', '-b', 'events', '-d', '-t', '300'],
         r'am_anr|am_crash|am_proc_died|wm_(pause|resume|stop|restart)_activity')]:
        try:
            lines = read(*adb, 'shell', *cmd, timeout=8).splitlines()
            (out/(name+'.log')).write_text('\n'.join(s[:500] for s in lines if re.search(match, s))+'\n')
        except (OSError, subprocess.SubprocessError) as exc:
            print('Diagnostic unavailable:', name, exc, flush=True)
    try:
        # Preserve the untruncated retained ANR event buffer even if the
        # framework is unavailable for dumpsys. This is diagnostic only.
        raw = subprocess.check_output([*adb, 'shell', 'logcat', '-b', 'events',
                                       '-d', '-s', 'am_anr'], timeout=8)
        (out/'anr-retained.log').write_bytes(raw)
    except (OSError, subprocess.SubprocessError) as exc:
        print('Retained ANR diagnostic unavailable:', exc, flush=True)


def lifecycle(steps, ios):
    require(set(steps) == {'cold','resume'}, 'Incomplete launch phases')
    a, b = steps['cold'], steps['resume']
    require(a['pid'] == b['pid'] > 0 and a['pausedUs'] == a['resumedUs'] == 0 and
            0 < a['entryUs'] <= a['afterFirstRasterUs'] < b['pausedUs'] < b['resumedUs']
            <= b['entryUs'] <= b['afterFirstRasterUs'], 'Invalid process or lifecycle order')
    for event in (a, b):
        require(event['hostUs'] > 0 and event['rss'] > 0, 'Missing launch sample')
        if ios:
            require(event['response'] == f"{PACKAGE_ID}: {event['pid']}", 'Wrong simulator process')
        else:
            require(event['osPid'] == event['pid'] and focus_matches(event['focus'], PACKAGE_ID),
                    'Journal PID or focus mismatch')
    if ios:
        match = re.fullmatch(r'com\.apple\.Preferences: ([1-9][0-9]*)', b['background'])
        require(match and int(match[1]) != a['pid'], 'Missing Settings PID')
    else:
        require(focus_matches(b['background'], SETTINGS) and b['pausedPid'] == a['pid'],
                'Settings did not background this Journal process')


ANDROID_BUILD = ['flutter', 'build', 'apk', '--debug', '--no-pub', '--target=' + LAUNCH]


def launch_apk(app, *, build):
    # The launch-only build now runs on its own worker. This receipt still
    # binds the installed APK to the exact source and observer.
    require(os.environ['PLATFORM'] == 'android' and
            read('git', 'rev-parse', 'HEAD', cwd=app) == os.environ['SOURCE_SHA'] and
            read('git', 'rev-parse', 'HEAD', cwd=HERE) == os.environ['RECIPE_SHA'] and
            digest(app/LAUNCH) == digest(HERE/'motion_review_launch.dart.in'), 'Wrong launch checkout')
    receipt = Path(os.environ['RUNNER_TEMP'])/'journal-launch-apk.json'
    apk = app/'build/app/outputs/flutter-apk/app-debug.apk'
    if build:
        require(not receipt.exists() and not apk.exists(), 'Expected clean launch build')
        subprocess.run(ANDROID_BUILD, cwd=app, check=True, timeout=1800)
    data = dict(command=ANDROID_BUILD, observerSHA256=digest(app/LAUNCH), binarySHA256=digest(apk),
                source=os.environ['SOURCE_SHA'], recipe=os.environ['RECIPE_SHA'])
    if build:
        dump(receipt, data)
    else:
        require(json.loads(receipt.read_bytes()) == data, 'Launch APK or provenance changed')
    return apk


IOS_BUILD = ['flutter', 'build', 'ios', '--simulator', '--debug', '--no-pub', '--target=' + LAUNCH]
IOS_BUNDLE = 'build/ios/iphonesimulator/Runner.app'
IOS_KERNEL = 'Frameworks/App.framework/flutter_assets/kernel_blob.bin'


def verify_ios_tour_kernel(receipt, device, built_hash, *, pid):
    # The reviewed product is a debug simulator bundle. Compare its unsigned
    # Dart payload, not a Mach-O signature that installation may legitimately alter.
    require(receipt['udid'] == device and receipt['deviceType'] == IOS_TYPE and
            receipt['runtime'] == IOS_RUNTIME and isinstance(built_hash,str) and
            re.fullmatch(r'[0-9a-f]{64}', built_hash) and
            receipt['installedSHA256'].get(IOS_KERNEL) == built_hash,
            'Wrong simulator or installed tour kernel differs from native build')
    from app_ios_evidence import MOTION_METHOD
    require(type(pid) is int and pid>0 and type(receipt.get('livePID')) is int and
            receipt['livePID'] == pid and receipt.get('method') == MOTION_METHOD,
            'Wrong native tour process receipt')


def ios_launch_build(app, out):
    # Producer-only launch build. The capture worker receives the sealed
    # app outside its own Flutter tour's Xcode build database.
    from ios_capture_supervisor import run_native_command
    require(not (app/IOS_BUNDLE).exists() and not (app/IOS_BUNDLE).is_symlink(), 'Expected clean launch build')
    log = out/'ios-launch-build.log'
    try:
        run_native_command(IOS_BUILD, app, log, 1800)
        require((app/IOS_BUNDLE/'Runner').is_file(), 'Missing launch executable')
    except Exception as exc:
        # Check for survivors (including workers outside the original group).
        # No process arguments, environment, global kills or lock deletion.
        report = dict(error=repr(exc), databases={})
        try:
            report['workers'] = [
                row.strip() for row in read('ps', '-axo', 'pid=,ppid=,pgid=,etime=,comm=', timeout=5).splitlines()
                if re.search(r'(?:/|\s)(?:xcodebuild|XCBBuildService|SWBBuildService|swift-frontend|dart)$', row)]
            for path in sorted((app/'build/ios').rglob('build.db'))[:4]:
                result = subprocess.run(['lsof','-nP','-t',str(path)], capture_output=True, text=True, timeout=5)
                report['databases'][str(path.relative_to(app))] = dict(
                    code=result.returncode, openPids=[int(x) for x in result.stdout.split() if x.isdecimal()])
        except (OSError, subprocess.SubprocessError) as error:
            report['diagnosticError'] = repr(error)
        dump(out/'ios-launch-failure.json', report)
        raise


def ios_launch_admission(app,out):
    from ios_launch_handoff import retain
    try:
        bundle,handoff=retain(app,out)
        return bundle,handoff['manifest']['binarySHA256'],digest(out/'launch-handoff.json')
    except Exception as exc:
        (out/'failure.txt').write_text('launch-handoff: '+repr(exc)+'\n')
        raise


def finish_ios_launch_stage(sim, device, stage, directory, result, video, resources, launched_pid, primary):
    """Preserve the actual failure; never terminate an unlaunched recording."""
    actions = [('recorder', video.abort), ('resources', resources.close),
               ('lifecycle-receipt', lambda: dump(directory/'lifecycle.json', result))]
    if stage == 'recorded':
        actions.append(('chapters-receipt', lambda: dump(directory/'chapters.json', dict(
            parts=video.parts, incomplete=video.current, failure=video.failure))))
    if launched_pid is not None:
        # A successful simctl launch of the exact app in our disposable device
        # is required before attempting a package-scoped termination.
        actions.append(('terminate', lambda: read(*sim, 'terminate', device, PACKAGE_ID)))
    failures = []
    for name, action in actions:
        try:
            action()
        except Exception as exc:
            failures.append((name,exc))
    if failures:
        report = [dict(step=name,error=repr(exc)) for name,exc in failures]
        print('iOS launch cleanup diagnostics:', json.dumps(report), flush=True)
        try:
            dump(directory/f'{stage}-cleanup-errors.json', report)
        except OSError as exc:
            print('Could not retain cleanup diagnostics:', repr(exc), flush=True)
        # A diagnostic tour on this device is only meaningful after the
        # previously launched app was actually terminated. Preserve the
        # original exception type/identity, including when its receipt fails.
        raised = primary if primary is not None else failures[0][1]
        if any(name == 'terminate' for name,_ in failures):
            raised.journal_unconfirmed_terminate = True
        if primary is None:
            raise raised



def startup(app, out, platform, device, size, launch_events, *, launch_bundle=None, launch_sha=None):
    """Measure the first enabled, hit-testable primary control in a clean install and the same process."""
    ios = platform == 'ios'
    sim = ['xcrun', 'simctl']
    adb = ['adb', '-s', device]
    if ios:
        build = IOS_BUILD
        bundle = launch_bundle
        require(isinstance(bundle,Path) and bundle.name=='Runner.app' and bundle.is_dir() and
                bundle.resolve(strict=True)==bundle and not bundle.is_relative_to(app.resolve()) and
                isinstance(launch_sha,str) and re.fullmatch(r'[0-9a-f]{64}',launch_sha) and
                (bundle/IOS_KERNEL).is_file() and digest(bundle/IOS_KERNEL)==launch_sha,
                'Missing admitted external debug launch simulator app/kernel')
        read(*sim, 'install', device, str(bundle), timeout=180)
        launch = [*sim, 'launch', device, PACKAGE_ID]
        background = [*sim, 'launch', device, 'com.apple.Preferences']
        binary = Path(read(*sim, 'get_app_container', device, PACKAGE_ID, 'app'))
        # The split producer always supplies the exact DEBUG Dart kernel.
        # No fallback to another Mach-O or stale launch build is admissible.
        require(binary.is_absolute() and binary.suffix=='.app' and binary.is_dir() and not binary.is_symlink() and
                binary.resolve(strict=True)!=bundle and (binary/IOS_KERNEL).is_file(),
                'Missing actual installed debug launch kernel')
        info=plistlib.loads((binary/'Info.plist').read_bytes())
        require(info.get('CFBundleIdentifier')==PACKAGE_ID and info.get('CFBundleExecutable')=='Runner',
                'Wrong installed simulator launch identity')
        signature = digest(binary/IOS_KERNEL)
        require(signature == launch_sha and signature == digest(bundle/IOS_KERNEL), 'Launch install mismatch')
    else:
        build = ANDROID_BUILD
        apk = launch_apk(app, build=False)
        read(*adb, 'install', '-t', str(apk), timeout=180)
        background = [*adb, 'shell', 'am', 'start', '-W', '-a', 'android.settings.SETTINGS', '-p', SETTINGS]
        require(read(*adb, 'shell', 'getprop', 'sys.boot_completed') == '1' and
                read(*adb, 'shell', 'getprop', 'init.svc.bootanim') in ('stopped', ''),
                'Android system services are not ready')
        # Make Settings, rather than a still-initializing launcher, the previous task.
        launch_status(background, timeout=30)
        foreground(adb, SETTINGS, timeout=20)
        apk_path = read(*adb, 'shell', 'pm', 'path', PACKAGE_ID).removeprefix('package:')
        require(re.fullmatch(r'/data/app/[\w./=+~-]+/base\.apk', apk_path), 'Unexpected launch install')
        signature = read(*adb, 'shell', 'sha256sum', apk_path).split()[0]
        require(signature == digest(apk), 'Launch APK mismatch')
    directory = out/'launch'
    directory.mkdir()
    launch_writer = AppleReview if ios else AndroidLaunch
    video = launch_writer({'cold', 'resume', 'returned'}, directory, platform, device, size, wait_ios=ios)
    result = dict(observerSHA256=digest(app/LAUNCH), binarySHA256=signature, command=build,
                  source=os.environ['SOURCE_SHA'], recipe=os.environ['RECIPE_SHA'],
                  method='First process without recording. Separate recorded process on the same install. '
                         'hostUs includes command, scheduling and loopback. entryUs starts at Dart entry '
                         'and ends after layout and hit testing. No screen presentation time is inferred.')
    for stage in ('measured', 'recorded'):
        if stage == 'recorded':
            # Re-establish the system foreground after terminating the measured
            # process. This is outside both lifecycle measurements.
            launch_status(background, timeout=210 if ios else 30)
            if ios:
                # Stable independent reference for the initial window crop.
                time.sleep(.8)
            else:
                foreground(adb, SETTINGS, timeout=20)
        steps = result[stage] = {}
        resources = ExitStack()
        ios_launched_pid = None
        try:
            if stage == 'recorded' and not ios:
                result['systemClock'] = resources.enter_context(seconds_on_avd(adb))
            for name in ('cold', 'resume'):
                evidence = {}
                if name == 'resume':
                    status = launch_status(background, timeout=210 if ios else 30)
                    if ios:
                        evidence['background'] = status
                    else:
                        evidence['background'] = foreground(adb, SETTINGS)
                        evidence['pausedPid'] = int(read(*adb, 'shell', 'pidof', PACKAGE_ID))
                    # Allow the platform transition to finish. Its actual paused
                    # and resumed events must still be proven by the Dart observer.
                    time.sleep(.45)
                if not ios:
                    launch = launcher_command(adb)
                if stage == 'recorded':
                    video.scene(name)
                before = time.monotonic_ns()
                status = launch_status(launch, timeout=210 if ios else 90)
                if ios:
                    launched = re.fullmatch(re.escape(PACKAGE_ID)+r': ([1-9][0-9]*)', status)
                    require(launched, 'No exact Journal process from simctl launch')
                    ios_launched_pid = int(launched[1])
                try:
                    observed, data = launch_events.get(timeout=60)
                except Empty as exc:
                    raise TimeoutError(f'No {stage} {name} callback after {status}') from exc
                require(data.pop('name') == name and observed > before, 'Unexpected launch event')
                data.update(hostUs=(observed-before)//1000, response=status, **evidence)
                steps[name] = data
                if not ios:
                    data['focus'] = foreground(adb, PACKAGE_ID)
                    data['osPid'] = int(read(*adb, 'shell', 'pidof', PACKAGE_ID))
                dump(directory/'lifecycle.json', result)
            lifecycle(steps, ios)
            if stage == 'recorded':
                if ios:
                    video.scene('returned')
                else:
                    video.returned(steps['resume']['pid'])
        finally:
            if ios:
                finish_ios_launch_stage(sim, device, stage, directory, result, video,
                                        resources, ios_launched_pid, sys.exc_info()[1])
            else:
                try:
                    video.abort()
                finally:
                    resources.close()
                    dump(directory/'lifecycle.json', result)
                if stage == 'recorded':
                    # Preserve actual recorder timestamps even if decoding later
                    # rejects the movie. This is diagnostic, not validation.
                    dump(directory/'chapters.json', dict(parts=video.parts, incomplete=video.current,
                                                         failure=video.failure))
                read(*adb, 'shell', 'am', 'force-stop', PACKAGE_ID)
    require(result['measured']['cold']['pid'] != result['recorded']['cold']['pid'],
            'Recorded launch reused the measurement process')
    return result, video


def android_ready(device):
    require(re.fullmatch(r'emulator-\d+',device), 'Expected disposable Android emulator')
    subprocess.run([sys.executable, HERE.parent/'acceptance/android_ready.py',
                    '--serial', device], check=True, timeout=120)


def emulator(out):
    from android_app import parse_device, display_settings
    # The H4 repeat saw sys.boot_completed=1, then activity Binder broken
    # pipe and wm density exit 224 before the old startup gate. Identify only
    # the disposable device before observing its actual stable OS state.
    adb = None
    stage = 'device-identity'
    try:
        listing = read('adb', 'devices', timeout=8).splitlines()
        rows = [line.split() for line in listing[1:] if line.strip()]
        require(listing[:1] == ['List of devices attached'] and len(rows) == 1 and
                len(rows[0]) == 2 and rows[0][1] == 'device' and
                re.fullmatch(r'emulator-\d+', rows[0][0]), 'Expected a single disposable emulator')
        device = rows[0][0]
        target = ['adb', '-s', device]
        avd = 'Journal_Pixel10_AppScreens'
        require(read(*target, 'shell', 'getprop', 'ro.boot.qemu.avd_name', timeout=8) == avd,
                'Unexpected AVD')
        console = read(*target, 'emu', 'avd', 'name', timeout=8)
        require(console.splitlines()[:1] == [avd], 'Unexpected AVD console name')
        adb = target

        stage = 'preconfiguration-readiness'
        # Same fail-closed launcher/ANR/capacity proof, before *any* WindowManager
        # or settings configuration. No service error is retried or swallowed.
        android_ready(device)

        stage = 'motion-image-identity'
        def shell(*args):
            return read(*adb, 'shell', *args)
        roots = [Path(os.environ['ANDROID_USER_HOME']), Path.home()/'.android']
        if os.environ.get('ANDROID_AVD_HOME'):
            roots.append(Path(os.environ['ANDROID_AVD_HOME']))
        configs = {f.resolve() for root in roots for f in root.rglob(f'{avd}.avd/config.ini')}
        require(len(configs) == 1, 'Missing or ambiguous AVD config')
        config = configs.pop()
        fingerprint = shell('getprop', 'ro.build.fingerprint')
        image = android_motion_image.admit(out, config, adb, read, fingerprint)

        stage = 'display-configuration'
        parse_device(config.read_text(), avd, console, shell('wm', 'size'),
                     shell('getprop', 'ro.build.version.sdk'), fingerprint, tablet=False)
        shell('settings', 'put', 'system', 'system_locales', 'ru-BY')
        for key in ('window_animation_scale', 'transition_animation_scale', 'animator_duration_scale'):
            shell('settings', 'put', 'global', key, '1.0')
            require(float(shell('settings', 'get', 'global', key)) == 1, 'Animations disabled')
        shell('wm', 'user-rotation', 'lock', '0')
        shell('wm', 'density', '400')
        return device, dict(environment='Android Emulator', model='Pixel 10', api='36',
                            fingerprint=fingerprint,
                            displaySize=display_settings(shell('wm', 'density')), **image)
    except Exception as exc:
        # capture() has not started its server/writer yet. Preserve the real
        # failure and diagnostics here, without inspecting an unverified device.
        (out/'failure.txt').write_text(stage + ': ' + repr(exc) + '\n')
        if adb is not None:
            try:
                diagnostics(adb, out)
            except Exception as diagnostic:
                # Diagnostic errors must never replace the original service
                # error that rejected this native run.
                print('Early Android diagnostics unavailable:', diagnostic, flush=True)
        raise


def tour_codec(platform):
    if platform != 'ios':
        return 'h264'
    # Keep the existing Xcode HEVC capability check. ScreenCaptureKit's
    # AVAssetWriter separately checks actual encoder support on this host.
    help_text = subprocess.check_output(['xcrun','simctl','help','io'], text=True,
                                        stderr=subprocess.STDOUT, timeout=30)
    require('recordVideo' in help_text and '--codec' in help_text and
            re.search(r'\bhevc\b', help_text, re.I), 'Simulator must support HEVC recording')
    return 'hevc'


def phases(sequence):
    return ['measure/'+name for name in sequence] + sequence + ['light/large', 'dark/large']


def engine_window(frames, low, high):
    """Quantiles on a single action; decompose the *same* p95 span frame."""
    require(type(low) is int and type(high) is int and 0 <= low < high, 'Invalid gesture bounds')
    observed = [f for f in frames if low < f[4] <= high]
    ids = [f[4] for f in observed]
    require(ids and all(a < b for a,b in zip(ids,ids[1:])), 'Missing or unordered frame timings')
    # totalSpan is vsyncStart through rasterFinish, not a screen presentation time.
    def gap(f):
        return f[3]-f[5]-f[1]-f[2]
    ranked = sorted(observed, key=lambda f:(f[3], f[4]))
    f = ranked[(95*len(ranked) + 99)//100 - 1]
    return dict(observedBounds=[ids[0], ids[-1]],
                vsyncOverheadUs=distribution(f[5] for f in observed),
                buildFinishToRasterStartUs=distribution(gap(f) for f in observed),
                p95SpanFrame=dict(frameId=f[4], vsyncOverheadUs=f[5], buildUs=f[1],
                                  buildFinishToRasterStartUs=gap(f), rasterUs=f[2], spanUs=f[3]),
                engine=summarize({'window':{'frameTimingsUs':observed}}))


def reversal(event, frames, previous_us):
    """Use the engine's frame IDs, not the HTTP or FrameTiming delivery batch."""
    bounds = event['reverseFrames']
    require(len(bounds) == 3 and all(type(x) is int for x in bounds)
            and 0 <= bounds[0] < bounds[1] < bounds[2], 'Invalid frame bounds')
    result = {}
    for name, low, high in zip(('tabs','rapid'), bounds, bounds[1:]):
        rows = event[name]
        require(len(rows) == 5 and all(len(t) == 7 and all(type(v) is int for v in t) for t in rows)
                and [t[0] for t in rows] == [3,0,3,1,0] and [t[4] for t in rows] == [-1,280,80,16,-1],
                'Interrupted tab sequence missing')
        require(previous_us < rows[0][1] and rows[-1][3] <= event['elapsedUs']
                and all(t[1] <= t[2] <= t[3] and low < t[5] <= high for t in rows),
                'Invalid pointer or frame clock')
        previous_us = rows[-1][3]
        merged = []
        for i,(a,b) in enumerate(zip(rows,rows[1:])):
            require(a[2] <= b[1] and b[1]-a[1] >= max(1,a[4]*1000)
                    and a[5] <= b[5], 'Overlapping or early contacts')
            if a[5] == b[5]:
                require(name == 'rapid' and i != 0 and a[6] == b[6] and b[2] <= a[3] <= b[3],
                        'Invalid shared draw')
                merged.append(i)
            else:
                require(a[3] <= b[1] and a[0] == a[6], 'Selection not confirmed')
        require(rows[-1][6] == rows[-1][0], 'Missing final selection')
        ids = {f[4] for f in frames if low < f[4] <= high}
        # A framework post-frame callback does not by itself prove a raster.
        elapsed = [b[1]-a[1] for a,b in zip(rows[1:],rows[2:])]
        result[name] = dict(downToDownUs=elapsed,
            lateUs=[dt-t[4]*1000 for dt,t in zip(elapsed,rows[1:])],
            superseded=merged, absentRasterIds=[t[5] for t in rows if t[5] not in ids],
            **engine_window(frames, low, high))
    return result


def phase_stats(events, sequence, prefix):
    batch = {k:events[prefix+k] for k in sequence}
    frames = [f for event in batch.values() for f in event['frameTimingsUs']]
    require(all(len(f)==6 and all(type(v) is int for v in f) for f in frames), 'Missing engine clocks')
    stats = summarize(batch)
    stats['gestures'] = {}
    stats['reversal'] = {}
    for theme in ('light','dark'):
        previous = -1
        for action in ('fold','refresh'):
            key = theme+'/'+action
            bounds = batch[key].get('gestureFrames')
            require(isinstance(bounds,list) and len(bounds) == 2 and all(type(v) is int for v in bounds)
                    and previous <= bounds[0] < bounds[1], 'Missing or overlapping gesture bounds')
            stats['gestures'][key] = engine_window(frames, *bounds)
            previous = bounds[1]
        require(previous <= batch[theme+'/reverse']['reverseFrames'][0], 'Reversal overlaps refresh')
        stats['reversal'][theme] = reversal(batch[theme+'/reverse'],frames,batch[theme+'/refresh']['elapsedUs'])
    return stats


def compare_passes(events, sequence):
    keys = phases(sequence)
    require(set(events) == set(keys), 'Missing observation')
    times = [events[k]['elapsedUs'] for k in keys]
    require(all(a < b for a,b in zip(times,times[1:])), 'Non-monotonic observations')
    require(len({events[k]['pid'] for k in keys}) == 1, 'Tour process changed')
    for theme in ['light', 'dark']:
        large = events[theme+'/large']
        require(large['loadUs'] > 0 and large['pumpUs'] > 0, 'Missing large store probe')
    return {label: phase_stats(events, sequence, prefix)
            for label, prefix in [('unrecorded','measure/'), ('recorded','')]}


def capture(app, out, platform, changed):
    require(os.getenv('GITHUB_ACTIONS') == 'true' and os.getenv('RUNNER_ENVIRONMENT') == 'github-hosted',
            'Recording requires an isolated GitHub-hosted worker')
    source = read('git', 'rev-parse', 'HEAD', cwd=app)
    recipe = read('git', 'rev-parse', 'HEAD', cwd=HERE)
    require(source == os.environ['SOURCE_SHA'] and recipe == os.environ['RECIPE_SHA'], 'Wrong checkout')
    require((source == recipe) == changed, 'Invalid comparison side')
    require(not read('git', 'diff', '--name-only', 'HEAD', '--', 'lib', cwd=app), 'Modified app code')
    spec = select_profile(platform, 'phone-portrait')
    out.mkdir(parents=True, exist_ok=False)
    os.environ.update(TAG='', JOURNAL_APP_DEVICE_RECEIPT=str(out / 'installed.json'))
    ios = platform == 'ios'
    if ios:
        from record import create_device
        from app_ios_evidence import motion_observer
        launch_bundle,launch_sha,launch_handoff_sha = ios_launch_admission(app,out)
        try:
            # Both H7 workers selected the correct toolchain before boot,
            # but static help still timed out. Pin the CLI now; each actual
            # fresh registry query proves capability and readiness within
            # the reserved original budget, before any Journal install.
            toolchain = ios_motion_host.bind_listapps_toolchain(out)
        except Exception as exc:
            (out/'failure.txt').write_text('preboot-listapps-toolchain: '+repr(exc)+'\n')
            raise
        device, metadata = create_device(spec['model'])
        metadata['launchHandoffSHA256'] = launch_handoff_sha
    else:
        from android_app import ensure_focus, view_metrics, PACKAGE
        from android_launch_handoff import retain, retire
        # The independently verified producer handoff is mandatory, with no
        # same-runner fallback build or guessed artifact.
        try:
            handoff = retain(app,out)
        except Exception as exc:
            (out/'failure.txt').write_text('launch-handoff: '+repr(exc)+'\n')
            raise
        device, metadata = emulator(out)
        metadata['launchHandoffSHA256'] = digest(out/'launch-handoff.json')
        adb = ['adb', '-s', device]

        def shell(*args):
            return read(*adb, 'shell', *args)
    sequence = expected(changed)
    checkpoints = phases(sequence)
    tour_writer = AppleReview if ios else Chapters
    writer = tour_writer(set(sequence), out, platform, device, spec['encodedFramebuffer'], wait_ios=ios,
                      chapter_plan=android_tour_plan(sequence) if not ios else None)
    events = {}
    pending = Queue()
    phase = 'launch'
    tour_activity = False

    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            nonlocal tour_activity
            # Even a malformed or rejected request is genuine activity; do
            # not classify it as a pristine settings/build failure.
            if phase == 'tour':
                tour_activity = True
            key = self.path.removeprefix('/')
            try:
                size = int(self.headers.get('Content-Length', '0'))
                require(0 < size < 1000000, 'Invalid sample length')
                event = json.loads(self.rfile.read(size))
                if phase == 'launch':
                    require(key in ('launch/cold', 'launch/resume') and
                            set(event) == {'entryUs', 'afterFirstRasterUs', 'rss', 'pid', 'pausedUs', 'resumedUs'} and
                            all(type(v) is int and v >= 0 for v in event.values()), 'Invalid launch event')
                    pending.put((time.monotonic_ns(), dict(event, name=key.split('/')[1])))
                    self.send_response(204)
                    self.end_headers()
                    return
                if key == 'install-ready':
                    require(ios and not events and set(event) == {'pid'} and
                            type(event['pid']) is int and event['pid'] > 0,
                            'Unexpected native install handshake')
                    observe_install.begin(event['pid'])
                    self.send_response(204)
                    self.end_headers()
                    return
                require(len(events) < len(checkpoints) and key == checkpoints[len(events)], 'Missing or unexpected event')
                require(set(event) == {'elapsedUs', 'rss', 'cacheBytes', 'frameTimingsUs', 'pid', 'tabs'} |
                        ({'loadUs', 'pumpUs'} if key.endswith('/large') else
                         {'rapid','reverseFrames'} if key.endswith('/reverse') else
                         {'gestureFrames'} if key.endswith(('/fold','/refresh')) else set()), 'Unexpected sample')
                require(type(event['pid']) is int and event['pid'] > 0, 'Invalid process')
                events[key] = event
                if ios:
                    observe_install(event['pid'])
                else:
                    ensure_focus(shell)
                    metadata['view'] = view_metrics(self.headers.get('x-journal-native-view'),
                                                    self.headers.get('x-journal-native-dpr'))
                    if not (out/'installed.json').exists():
                        base = shell('pm', 'path', PACKAGE)
                        require(re.fullmatch(r'package:/data/app/[\w./=+~-]+/base\.apk', base), 'Unknown APK path')
                        installed = shell('sha256sum', base.removeprefix('package:')).split()[0]
                        dump(out/'installed.json', dict(package=PACKAGE, installedSHA256=installed))
                try:
                    pid = str(event['pid'])
                    # Aggregate process CPU from the same app only, not system-wide telemetry.
                    event['cpuTime'] = (read('ps', '-p', pid, '-o', 'time=') if ios else
                                        shell('ps', '-p', pid, '-o', 'TIME').splitlines()[-1])
                except (subprocess.SubprocessError, OSError, IndexError):
                    event['cpuTime'] = None
                dump(out/'samples.json', events)
                if key == 'measure/'+sequence[-1]:
                    require(not writer.seen and writer.process is None, 'Recorder active during measurement')
                    dump(out/'unrecorded.json', dict(
                        source=source, recipe=recipe, platform=platform, run=os.environ['GITHUB_RUN_ID'],
                        attempt=os.environ['GITHUB_RUN_ATTEMPT'], scenes=list(events),
                        frameTimes=phase_stats(events, sequence, 'measure/'), samples=events, installedReceipt=digest(out/'installed.json')))
                    writer.codec = tour_codec(platform)
                if key in sequence:
                    writer.scene(key)
                self.send_response(204)
                self.end_headers()
            except Exception as error:
                writer.failure = str(error)
                self.send_error(500, 'Native observation failed')
                if ios and phase == 'tour' and key == 'install-ready':
                    # The shared 35s authority deadline has not changed. Only
                    # after the HTTP500 retain the original stage timings,
                    # before attempting any optional host diagnostics.
                    authority_timeout = ios_motion_host.authority_timeout(error,device)
                    report = observe_install.failure_diagnostic()
                    if report is not None:
                        ios_motion_host.capture_install_observation(out,device,report,
                                                                    include_host=not authority_timeout)
                    if authority_timeout:
                        # No alternate installed-app witness or extended deadline.
                        ios_motion_host.capture_timeout(out,device,'tour',error)

    server = HTTPServer(('127.0.0.1', 8765), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    anrs = None
    try:
        if ios:
            # CoreSimulator reported Booted on failed hosts where app-container
            # queries later stalled. One public app-registry readiness check
            # precedes all Journal installation/activity and timing.
            ios_motion_host.preflight(out,device,toolchain)
        if not ios:
            from android_anr import AnrWindow
            # Keep the original postconfiguration readiness gate: locale,
            # rotation and density changes must not hide startup corruption.
            android_ready(device)
            anrs = AnrWindow(out, device)
            anrs.start()
            read(*adb, 'reverse', 'tcp:8765', 'tcp:8765')
        launch_error = None
        try:
            if ios:
                launch, video = startup(app, out, platform, device, spec['encodedFramebuffer'], pending,
                                        launch_bundle=launch_bundle,launch_sha=launch_sha)
            else:
                launch, video = startup(app, out, platform, device, spec['encodedFramebuffer'], pending)
            require(pending.empty(), 'Duplicate launch event')
        except Exception as exc:
            # Keep the diagnostic tour independent. This run must still fail.
            launch_error = exc
            (out/'launch-error.txt').write_text(repr(exc))
            print('Launch gate failed:', repr(exc), flush=True)
            if ios:
                ios_motion_host.capture_timeout(out,device,'launch',exc)
            if ios and getattr(exc, 'journal_unconfirmed_terminate', False):
                # The exact prior process may still be running, and the same
                # CoreSimulator service may still be wedged. Never build or
                # start another app tour on this unconfirmed device.
                print('iOS launch termination unconfirmed; skipping diagnostic tour', flush=True)
                raise
            if not ios:
                diagnostics(adb, out)
        if ios:
            try:
                # The launch app may intentionally still be installed; the
                # tour will reinstall. No launch receipt is used as authority.
                ios_motion_host.preflight(out,device,toolchain,stage='tour')
            except Exception as readiness:
                if launch_error is not None:
                    raise launch_error from readiness
                raise
            observe_install = motion_observer(device, app)
        else:
            # The launch producer's debug signature is isolated. Never let
            # Flutter retry a conflicting install or remove an unknown app.
            # Both completed launch lifecycles use the same original install.
            if launch_error is not None:
                raise launch_error
            retired = retire(adb,launch,handoff['manifest']['binarySHA256'],lifecycle=lifecycle)
            dump(out/'launch-retired.json',retired)
            metadata['launchRetiredSHA256'] = digest(out/'launch-retired.json')
        phase = 'tour'
        command = ['flutter', 'test', '--no-pub', '-d', device, '--reporter', 'expanded',
                   '--dart-define=REVIEW_DEVICE=true', '--dart-define=REVIEW_CHANGED=' + str(changed).lower(),
                   '--dart-define=JOURNAL_CLOCK=' + capture_clock(app), *capture_artwork_args(app), TARGET]
        if ios:
            from ios_capture_supervisor import guarded_capture
            # The actual baseline built successfully then emitted neither a Dart
            # scenario nor a native callback for over an hour. Use the existing
            # bounded post-Xcode watchdog; keep the genuine full-tour deadline
            # and never retry or promote a failed recording as evidence.
            guarded_capture(command, app, out.parent/'tour.log', device,
                            pristine=lambda: not tour_activity and not events and not observe_install.started,
                            launch_timeout=300, total_timeout=4100,
                            motion_step_timeout=120, motion_steps=ios_motion_steps(changed))
        else:
            subprocess.run(command, cwd=app, check=True, timeout=4100)
        require(list(events) == checkpoints, 'Incomplete gesture sequence')
        install_proof = {}
        installed = json.loads((out/'installed.json').read_text())
        if ios:
            kernel_sha = digest(app/IOS_BUNDLE/IOS_KERNEL)
            verify_ios_tour_kernel(installed, device, kernel_sha, pid=events[checkpoints[0]]['pid'])
            install_proof['builtKernelSHA256'] = kernel_sha
        else:
            metadata['anrWindow'] = anrs.finish()
            require(installed['installedSHA256'] == digest(app/'build/app/outputs/flutter-apk/app-debug.apk'),
                    'Installed APK mismatch')
        stats = compare_passes(events, sequence)
        dump(out/'samples.json', events)
        dump(out/'tour.json', dict(source=source, recipe=recipe, frameTimes=stats, codec=writer.codec,
                                    scenes=list(events), installedReceipt=digest(out/'installed.json'),
                                    testSHA256=digest(app/TARGET), fixtureSHA256=digest(app/'integration_test/fixture.dart'),
                                    chapters=writer.parts, sampleSHA256=digest(out/'samples.json'), **install_proof))
        chapters = writer.finish()
        if launch_error:
            raise RuntimeError('Launch gate failed independently of the recorded tour') from launch_error
        launch = dict(launch, chapters=video.finish())
        if not ios:
            clock_receipt(launch['systemClock'])
            part, = launch['chapters']
            part['deviceProof'] = verify_launch(out/'launch'/part['file'], part)
        else:
            for folder, recorder in ((out,writer),(out/'launch',video)):
                for part in recorder.parts:
                    verify_window(folder/part['file'], part, recorder.codec)
        dump(out/'review.json', dict(
            run=os.environ['GITHUB_RUN_ID'], attempt=os.environ['GITHUB_RUN_ATTEMPT'], source=source, recipe=recipe,
            target=platform, changed=changed, device=metadata, scenes=sequence, chapters=chapters,
            launch=launch, launchChapterReceipt=digest(out/'launch/chapters.json'),
            tourCodec=writer.codec, frameTimes=stats,
            unrecordedSHA256=digest(out/'unrecorded.json'), toolchain=json.loads(read('flutter', '--version', '--machine', cwd=app)),
            testSHA256=digest(app/TARGET), fixtureSHA256=digest(app/'integration_test/fixture.dart'),
            installedReceipt=digest(out/'installed.json'), sampleSHA256=digest(out/'samples.json'),
            lockSHA256=digest(app/'pubspec.lock'), command=command,
            tabsFormat=['destination', 'routerDownUs', 'routerUpUs', 'checkedUs', 'requestedIntervalMsOrMinusOne'],
            reverseFormat='tabs and rapid append postFrameId and selectedIndex. checkedUs is post-frame. '
                          'Bounds exclude the start and include the end. Report lateUs and superseded indices separately.',
            engineFormat=['vsyncStartUs','buildUs','rasterUs','spanUs','frameId','vsyncOverheadUs'],
            cpuFormat='Cumulative ps CPU time as reported. Coarse resolution, null if unavailable.',
            limits='Hosted debug. Same process, unrecorded first, then warm recorded gestures. '
                   'Whole-pass timings include setup and host waits. Compare like gestures and the same theme: '
                   'fold includes timer morph and collapse/expand; refresh and tab lanes have separate engine bounds. '
                   'p95SpanFrame contains phases of that ranked frame, not independently ranked components. '
                   'End of raster is not display presentation. Large runs are separate after recording. '
                   'Over-budget counts are not dropped frames. Tour recording starts on welcome. Startup is a separate debug recording. Demo data, bell changes '
                   'and group setup are controlled fixtures. Large workload excludes encoding and native I/O.'))
        print(json.dumps(stats))
    except Exception as exc:
        (out/'failure.txt').write_text(repr(exc) + '\n' + str(writer.failure))
        if not ios and not (out/'events.log').exists():
            diagnostics(adb, out)
        raise
    finally:
        if anrs is not None:
            anrs.stop()
        if ios:
            dispose_ios_capture(out,device,server,thread,writer,sys.exc_info()[1])
        else:
            server.shutdown()
            server.server_close()
            thread.join()
            writer.abort()
            subprocess.run([*adb, 'reverse', '--remove', 'tcp:8765'], timeout=30, check=False)


def dispose_ios_capture(out, device, server, thread, writer, primary):
    """Dispose only this recorded simulator, without hiding the native failure."""
    def join_server():
        thread.join(timeout=5)
        require(not thread.is_alive(), 'Motion callback server did not stop')

    actions = [('server-shutdown',server.shutdown),('server-close',server.server_close),
               ('server-thread',join_server),('recorder',writer.abort)]
    for step in ('shutdown','delete'):
        actions.append(('simctl-'+step, lambda step=step: subprocess.run(
            ['xcrun','simctl',step,device],timeout=90,check=True)))
    failures = []
    for name,action in actions:
        try:
            action()
        except Exception as exc:
            failures.append((name,exc))
    if failures:
        report = [dict(step=name,error=repr(exc)) for name,exc in failures]
        print('iOS capture cleanup diagnostics:',json.dumps(report),flush=True)
        try:
            dump(out/'ios-cleanup-errors.json',report)
        except OSError as exc:
            print('Could not retain scoped cleanup diagnostics:',repr(exc),flush=True)
        if primary is None:
            raise failures[0][1]


def verify_launch_chapter_receipt(path, sha, chapters):
    require(digest(path) == sha, 'Launch chapter receipt digest changed')
    raw = json.loads(path.read_text())
    require(set(raw) == {'parts','incomplete','failure'} and
            raw['incomplete'] is None and raw['failure'] is None and
            len(raw['parts']) == len(chapters) and
            all(set(a) == ({'file','scenes','started','ended','firstFrame','requested','requestClock','stopClock','idr'}
                          if b.get('firstFrame') == READY else
                          {'file','scenes','started','ended','firstFrame','requested','ready','ledger','reference','device'}
                          if b.get('firstFrame') == WINDOW_READY else {'file','scenes','started','ended','firstFrame','requested'}
                          if 'firstFrame' in b else {'file','scenes','started','ended'}) and
                a == {k:b[k] for k in a} for a,b in zip(raw['parts'],chapters)),
            'Launch chapter receipts changed')


def verify(out):
    """Re-decode original assets, binding them to the reviewed PR source and toolchain."""
    r = json.loads((out/'review.json').read_text())
    for k, env in [('source','SOURCE_SHA'), ('recipe','RECIPE_SHA'), ('target','PLATFORM'),
                   ('run','GITHUB_RUN_ID'), ('attempt','GITHUB_RUN_ATTEMPT')]:
        require(r[k] == os.environ[env], 'Wrong ' + k)
    changed = os.environ['SIDE'] == 'candidate'
    require(r['changed'] is changed and changed == (r['source'] == r['recipe']), 'Wrong side')
    if r['target'] == 'android':
        from android_launch_handoff import verify as verify_handoff
        verify_handoff(out,r)
        from android_anr import evidence
        command = r['command']
        require(command.count('-d') == 1 and
                r['device']['anrWindow'] == evidence(out,command[command.index('-d')+1]),
                'Android ANR evidence mismatch')
        android_motion_image.verify(out,r,command[command.index('-d')+1])
    require(r['scenes'] == expected(changed), 'Missing route')
    size = select_profile(r['target'], 'phone-portrait')['encodedFramebuffer']
    require(r['tourCodec'] == ('hevc' if r['target']=='ios' else 'h264'), 'Unexpected tour codec')
    for folder, parts, sequence in [(out, r['chapters'], r['scenes']),
                                    (out/'launch', r['launch']['chapters'], ['cold', 'resume', 'returned'])]:
        require([s['id'] for p in parts for s in p['scenes']] == sequence, 'Missing video scene')
        if folder == out and r['target'] == 'android':
            verify_chapter_plan(parts, android_tour_plan(sequence), frames=True)
        for i, p in enumerate(parts, 1):
            require(p['file'] == f'chapter-{i:03d}.mp4', 'Unexpected chapter name')
            if r['target'] == 'ios':
                require(p['firstFrame'] == WINDOW_READY and p['device'] == r['chapters'][0]['device'] and
                        0 <= p['requested'] <= p['started'] < p['ended'], 'Missing first frame receipt')
            path = folder / p['file']
            require(path.is_file() and not path.is_symlink(), 'Missing video')
            codec = r['tourCodec'] if folder == out else 'h264'
            evidence = probe(path, size, platform=r['target'], codec=codec)
            if r['target'] == 'ios':
                verify_window(path,p,codec)
            if folder != out and r['target'] == 'android':
                clock_receipt(r['launch']['systemClock'])
                require(len(parts) == 1 and p['deviceProof'] == verify_launch(path, p),
                        'Android launch clock or pixels changed')
            require(all(p[k] == v for k,v in evidence.items()), 'Video mismatch')
            require(all(0 <= s['wallOffsetSeconds'] <= p['durationSeconds'] + 1.5 for s in p['scenes']),
                    'Event outside recording')
    require(r['installedReceipt'] == digest(out/'installed.json') and r['sampleSHA256'] == digest(out/'samples.json'),
            'Evidence mismatch')
    events = json.loads((out/'samples.json').read_text())
    require(compare_passes(events, r['scenes']) == r['frameTimes'], 'Metrics mismatch')
    first = json.loads((out/'unrecorded.json').read_text())
    keys = ['measure/'+name for name in r['scenes']]
    require(digest(out/'unrecorded.json') == r['unrecordedSHA256'] and
            first['platform'] == r['target'] and first['scenes'] == keys and
            first['frameTimes'] == r['frameTimes']['unrecorded'] and
            first['samples'] == {k: events[k] for k in keys} and
            all(first[k] == r[k] for k in ('source','recipe','run','attempt','installedReceipt')),
            'Unrecorded evidence mismatch')
    tour = json.loads((out/'tour.json').read_text())
    require(len(tour['chapters']) == len(r['chapters']) and
            all(a == {k:b[k] for k in a} and all(k in a for k in ('file','scenes','started','ended'))
                for a,b in zip(tour['chapters'], r['chapters'])), 'Chapter receipts changed')
    require(tour['scenes'] == phases(r['scenes']) and tour['codec'] == r['tourCodec'] and
            all(tour[k] == r[k] for k in ('source','recipe','frameTimes','sampleSHA256',
                                          'installedReceipt','testSHA256','fixtureSHA256')),
            'Tour evidence mismatch')
    verify_launch_chapter_receipt(out/'launch/chapters.json', r['launchChapterReceipt'], r['launch']['chapters'])
    observation = json.loads((out/'launch/lifecycle.json').read_text())
    require(observation == {k:v for k,v in r['launch'].items() if k != 'chapters'} and
            observation['source'] == r['source'] and observation['recipe'] == r['recipe'], 'Launch evidence mismatch')
    for stage in ('measured','recorded'):
        lifecycle(observation[stage], r['target'] == 'ios')
    require(observation['measured']['cold']['pid'] != observation['recorded']['cold']['pid'],
            'No independent recording process')
    receipt = json.loads((out/'installed.json').read_text())
    if r['target'] == 'ios':
        from ios_launch_handoff import verify as verify_ios_handoff
        verify_ios_handoff(out,r)
        verify_ios_tour_kernel(receipt, r['chapters'][0]['device'], tour['builtKernelSHA256'],
                               pid=events[phases(r['scenes'])[0]]['pid'])
        require(receipt['bundleID'] == PACKAGE_ID and receipt['sourceSHA'] == r['source'] and
                receipt['recipeSHA'] == r['recipe'] and receipt['fixtureSHA256'] == r['testSHA256'] and
                receipt['model'] == 'iPhone 17', 'Wrong simulator install')
    else:
        require(receipt['package'] == PACKAGE_ID and re.fullmatch(r'[a-f0-9]{64}', receipt['installedSHA256']),
                'Wrong Android install')
    print(r['source'], r['target'], r['frameTimes'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('command', choices=['prepare', 'build-launch', 'build-ios-launch', 'record', 'verify'])
    parser.add_argument('--app', type=Path)
    parser.add_argument('--out', type=Path)
    args = parser.parse_args()
    if args.command == 'verify':
        require(args.out, 'Expected an evidence directory')
        verify(args.out)
    else:
        require(args.app, 'Expected an application checkout')
        app = args.app.resolve()
        require(app != HERE.parents[1] and subprocess.run(['git', 'symbolic-ref', '-q', 'HEAD'], cwd=app).returncode == 1,
                'A detached, separate test checkout is required')
        if args.command == 'prepare':
            install_harness(app)
        elif args.command == 'build-launch':
            launch_apk(app, build=True)
        elif args.command == 'build-ios-launch':
            from ios_launch_handoff import context, BUILD_DIR
            context(app)
            build_out=Path(os.environ['RUNNER_TEMP'])/BUILD_DIR
            build_out.mkdir(exist_ok=False)
            ios_launch_build(app,build_out)
        else:
            capture(app, Path(os.environ['RUNNER_TEMP'])/'motion-review', os.environ['PLATFORM'],
                    os.environ['SIDE'] == 'candidate')
