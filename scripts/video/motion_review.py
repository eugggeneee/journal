"""Read-only PR evidence. Native debug integration tests on disposable hosted phones."""
import argparse
import json
import math
import os
from pathlib import Path
import re
import time
from queue import Empty, Queue
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

from native import Chapters, capture_artwork_args, capture_clock, digest, dump, read, require, select_profile, video_binding, probe

HERE = Path(__file__).resolve().parent
TARGET = 'integration_test/journal_screens_test.dart'


def expected(changed):
    names = ['welcome', 'intro', 'home', 'fold', 'refresh', 'reverse']
    if changed:
        names.append('medium')
    names.extend(['sheet', 'journal-2', 'journal-3'])
    return [theme + '/' + name for theme in ['light', 'dark'] for name in names]


def distribution(samples):
    ordered = sorted(samples)
    require(ordered and all(type(x) is int and x >= 0 for x in ordered), 'Missing engine frame data')
    return [ordered[math.ceil(p * len(ordered)) - 1] for p in (.50, .95, .99)]


def summarize(events):
    frames = [f for e in events.values() for f in e['frameTimingsUs']]
    require(all(len(f) == 4 and all(type(x) is int for x in f) for f in frames), 'Bad engine frame data')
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
        if focus_matches(rows, package):
            return rows
        require(time.monotonic() < end, f'Expected foreground {package}, observed {rows}')
        time.sleep(.15)


def diagnostics(adb, out):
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


def startup(app, out, platform, device, size, launch_events):
    """Measure the first enabled, hit-testable primary control in a clean install and the same process."""
    ios = platform == 'ios'
    sim = ['xcrun', 'simctl']
    adb = ['adb', '-s', device]
    target = ['ios', '--simulator'] if ios else ['apk']
    build = ['flutter', 'build', *target, '--debug', '--no-pub', '--target=' + LAUNCH]
    subprocess.run(build, cwd=app, check=True, timeout=1800)
    if ios:
        bundle = app / 'build/ios/iphonesimulator/Runner.app'
        require(bundle.is_dir(), 'Missing simulator app')
        read(*sim, 'install', device, str(bundle), timeout=180)
        launch = [*sim, 'launch', device, PACKAGE_ID]
        background = [*sim, 'launch', device, 'com.apple.Preferences']
        binary = Path(read(*sim, 'get_app_container', device, PACKAGE_ID, 'app'))
        rel = 'Frameworks/App.framework/flutter_assets/kernel_blob.bin'
        if not (binary/rel).is_file():
            rel = 'Frameworks/App.framework/App'
        signature = digest(binary/rel)
        require(signature == digest(bundle/rel), 'Launch install mismatch')
    else:
        apk = app / 'build/app/outputs/flutter-apk/app-debug.apk'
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
    video = Chapters({'cold', 'resume', 'returned'}, directory, platform, device, size)
    result = dict(observerSHA256=digest(app/LAUNCH), binarySHA256=signature, command=build,
                  source=os.environ['SOURCE_SHA'], recipe=os.environ['RECIPE_SHA'],
                  method='First process without recording. Separate recorded process on the same install. '
                         'hostUs includes command, scheduling and loopback. entryUs starts at Dart entry '
                         'and ends after layout and hit testing. No screen presentation time is inferred.')
    for stage in ('measured', 'recorded'):
        steps = result[stage] = {}
        try:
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
                video.scene('returned')
        finally:
            dump(directory/'lifecycle.json', result)
            video.abort()
            if ios:
                read(*sim, 'terminate', device, PACKAGE_ID)
            else:
                read(*adb, 'shell', 'am', 'force-stop', PACKAGE_ID)
    require(result['measured']['cold']['pid'] != result['recorded']['cold']['pid'],
            'Recorded launch reused the measurement process')
    return result, video


def emulator():
    from android_app import parse_device, display_settings
    devices = [line.split()[0] for line in read('adb', 'devices').splitlines() if line.strip().endswith('device')]
    require(len(devices) == 1 and re.fullmatch(r'emulator-\d+', devices[0]), 'Expected a single disposable emulator')
    adb = ['adb', '-s', devices[0]]

    def shell(*args):
        return read(*adb, 'shell', *args)
    avd = 'Journal_Pixel10_AppScreens'
    require(shell('getprop', 'ro.boot.qemu.avd_name') == avd, 'Unexpected AVD')
    roots = [Path(os.environ['ANDROID_USER_HOME']), Path.home()/'.android']
    if os.environ.get('ANDROID_AVD_HOME'):
        roots.append(Path(os.environ['ANDROID_AVD_HOME']))
    configs = {f.resolve() for root in roots for f in root.rglob(f'{avd}.avd/config.ini')}
    require(len(configs) == 1, 'Missing or ambiguous AVD config')
    config = configs.pop()
    fingerprint = shell('getprop', 'ro.build.fingerprint')
    parse_device(config.read_text(), avd, read(*adb, 'emu', 'avd', 'name'), shell('wm', 'size'),
                 shell('getprop', 'ro.build.version.sdk'), fingerprint, tablet=False)
    shell('settings', 'put', 'system', 'system_locales', 'ru-BY')
    for key in ('window_animation_scale', 'transition_animation_scale', 'animator_duration_scale'):
        shell('settings', 'put', 'global', key, '1.0')
        require(float(shell('settings', 'get', 'global', key)) == 1, 'Animations disabled')
    shell('wm', 'user-rotation', 'lock', '0')
    shell('wm', 'density', '400')
    return devices[0], dict(environment='Android Emulator', model='Pixel 10', api='36',
                            fingerprint=fingerprint, configSHA256=digest(config),
                            displaySize=display_settings(shell('wm', 'density')))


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
        from app_ios_evidence import observe
        device, metadata = create_device(spec['model'])
    else:
        from android_app import ensure_focus, view_metrics, PACKAGE
        device, metadata = emulator()
        adb = ['adb', '-s', device]

        def shell(*args):
            return read(*adb, 'shell', *args)
    sequence = expected(changed)
    checkpoints = sequence + ['light/large', 'dark/large']
    writer = Chapters(set(sequence), out, platform, device, spec['encodedFramebuffer'])
    events = {}
    pending = Queue()
    phase = 'launch'

    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            try:
                key = self.path.removeprefix('/')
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
                require(len(events) < len(checkpoints) and key == checkpoints[len(events)], 'Missing or unexpected event')
                require(set(event) == {'elapsedUs', 'rss', 'cacheBytes', 'frameTimingsUs', 'pid', 'tabs'} |
                        ({'loadUs', 'pumpUs'} if key.endswith('/large') else set()), 'Unexpected sample')
                require(type(event['pid']) is int and event['pid'] > 0, 'Invalid process')
                events[key] = event
                if ios:
                    observe(device, app)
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
                if key in sequence:
                    writer.scene(key)
                self.send_response(204)
                self.end_headers()
            except Exception as error:
                writer.failure = str(error)
                self.send_error(500, 'Native observation failed')

    server = HTTPServer(('127.0.0.1', 8765), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        if not ios:
            read(*adb, 'reverse', 'tcp:8765', 'tcp:8765')
        launch_error = None
        try:
            launch, video = startup(app, out, platform, device, spec['encodedFramebuffer'], pending)
            require(pending.empty(), 'Duplicate launch event')
        except Exception as exc:
            # Keep the diagnostic tour independent. This run must still fail.
            launch_error = exc
            (out/'launch-error.txt').write_text(repr(exc))
            print('Launch gate failed:', repr(exc), flush=True)
            if not ios:
                diagnostics(adb, out)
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
                            pristine=lambda: not events, launch_timeout=300, total_timeout=4100)
        else:
            subprocess.run(command, cwd=app, check=True, timeout=4100)
        require(list(events) == checkpoints, 'Incomplete gesture sequence')
        if not ios:
            installed = json.loads((out/'installed.json').read_text())
            require(installed['installedSHA256'] == digest(app/'build/app/outputs/flutter-apk/app-debug.apk'),
                    'Installed APK mismatch')
        stats = summarize(events)
        dump(out/'samples.json', events)
        dump(out/'tour.json', dict(source=source, recipe=recipe, frameTimes=stats, scenes=list(events),
                                    chapters=writer.parts, sampleSHA256=digest(out/'samples.json')))
        chapters = writer.finish()
        if launch_error:
            raise RuntimeError('Launch gate failed independently of the recorded tour') from launch_error
        launch = dict(launch, chapters=video.finish())
        dump(out/'review.json', dict(
            run=os.environ['GITHUB_RUN_ID'], attempt=os.environ['GITHUB_RUN_ATTEMPT'], source=source, recipe=recipe,
            target=platform, changed=changed, device=metadata, scenes=sequence, chapters=chapters,
            launch=launch, frameTimes=stats, toolchain=json.loads(read('flutter', '--version', '--machine', cwd=app)),
            testSHA256=digest(app/TARGET), fixtureSHA256=digest(app/'integration_test/fixture.dart'),
            installedReceipt=digest(out/'installed.json'), sampleSHA256=digest(out/'samples.json'),
            lockSHA256=digest(app/'pubspec.lock'), command=command,
            tabsFormat=['destination', 'beforeTapUs', 'afterTapUs', 'selectedAfterPumpUs', 'requestedHoldMsOrMinusOne'],
            cpuFormat='Cumulative ps CPU time as reported. Coarse resolution, null if unavailable.',
            limits='Hosted debug, not device profile. Engine timings are batched and recording adds overhead. '
                   'Over-budget counts are not dropped frames. Tour recording starts on welcome. Startup is a separate debug recording. Demo data, bell changes '
                   'and group setup are controlled fixtures. Large workload excludes encoding and native I/O.'))
        print(json.dumps(stats))
    except Exception as exc:
        (out/'failure.txt').write_text(repr(exc) + '\n' + str(writer.failure))
        if not ios and not (out/'events.log').exists():
            diagnostics(adb, out)
        raise
    finally:
        server.shutdown()
        server.server_close()
        thread.join()
        writer.abort()
        if ios:
            for step in ['shutdown', 'delete']:
                subprocess.run(['xcrun', 'simctl', step, device], timeout=90, check=False)
        else:
            subprocess.run([*adb, 'reverse', '--remove', 'tcp:8765'], timeout=30, check=False)


def verify(out):
    """Re-decode original assets, binding them to the reviewed PR source and toolchain."""
    r = json.loads((out/'review.json').read_text())
    for k, env in [('source','SOURCE_SHA'), ('recipe','RECIPE_SHA'), ('target','PLATFORM'),
                   ('run','GITHUB_RUN_ID'), ('attempt','GITHUB_RUN_ATTEMPT')]:
        require(r[k] == os.environ[env], 'Wrong ' + k)
    changed = os.environ['SIDE'] == 'candidate'
    require(r['changed'] is changed and changed == (r['source'] == r['recipe']), 'Wrong side')
    require(r['scenes'] == expected(changed), 'Missing route')
    size = select_profile(r['target'], 'phone-portrait')['encodedFramebuffer']
    for folder, parts, sequence in [(out, r['chapters'], r['scenes']),
                                    (out/'launch', r['launch']['chapters'], ['cold', 'resume', 'returned'])]:
        require([s['id'] for p in parts for s in p['scenes']] == sequence, 'Missing video scene')
        for i, p in enumerate(parts, 1):
            require(p['file'] == f'chapter-{i:03d}.mp4', 'Unexpected chapter name')
            path = folder / p['file']
            require(path.is_file() and not path.is_symlink(), 'Missing video')
            require(all(p[k] == v for k,v in probe(path, size, platform=r['target']).items()), 'Video mismatch')
            require(all(0 <= s['wallOffsetSeconds'] <= p['durationSeconds'] + 1.5 for s in p['scenes']),
                    'Event outside recording')
    require(r['installedReceipt'] == digest(out/'installed.json') and r['sampleSHA256'] == digest(out/'samples.json'),
            'Evidence mismatch')
    events = json.loads((out/'samples.json').read_text())
    checkpoints = r['scenes'] + ['light/large', 'dark/large']
    require(set(events) == set(checkpoints) and summarize(events) == r['frameTimes'], 'Metrics mismatch')
    clock = [events[s]['elapsedUs'] for s in checkpoints]
    require(all(a < b for a,b in zip(clock, clock[1:])), 'Non-monotonic observations')
    for theme in ['light','dark']:
        tabs = events[theme+'/reverse']['tabs']
        require([t[0] for t in tabs] == [3,0,3,1,0] and [t[4] for t in tabs] == [-1,280,80,16,-1] and
                all(t[1] <= t[2] <= t[3] for t in tabs), 'Interrupted tab sequence missing')
        e = events[theme+'/large']
        require(e['pumpUs'] > 0 and e['loadUs'] > 0, 'Missing large store probe')
    observation = json.loads((out/'launch/lifecycle.json').read_text())
    require(observation == {k:v for k,v in r['launch'].items() if k != 'chapters'} and
            observation['source'] == r['source'] and observation['recipe'] == r['recipe'], 'Launch evidence mismatch')
    for stage in ('measured','recorded'):
        lifecycle(observation[stage], r['target'] == 'ios')
    require(observation['measured']['cold']['pid'] != observation['recorded']['cold']['pid'],
            'No independent recording process')
    receipt = json.loads((out/'installed.json').read_text())
    if r['target'] == 'ios':
        require(receipt['bundleID'] == PACKAGE_ID and receipt['sourceSHA'] == r['source'] and
                receipt['recipeSHA'] == r['recipe'] and receipt['fixtureSHA256'] == r['testSHA256'] and
                receipt['model'] == 'iPhone 17', 'Wrong simulator install')
    else:
        require(receipt['package'] == PACKAGE_ID and re.fullmatch(r'[a-f0-9]{64}', receipt['installedSHA256']),
                'Wrong Android install')
    print(r['source'], r['target'], r['frameTimes'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('command', choices=['prepare', 'record', 'verify'])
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
        else:
            capture(app, Path(os.environ['RUNNER_TEMP'])/'motion-review', os.environ['PLATFORM'],
                    os.environ['SIDE'] == 'candidate')
