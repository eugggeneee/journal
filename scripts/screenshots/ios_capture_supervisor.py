"""Bounded iOS screenshot runner recovery; never retries application evidence.

Flutter 3.50.3's Xcode settings lookup defaults to 60s (+ one retry) and
hides exceptions in verbose trace. A cold Intel runner can fail before the
application is built. Warm only the generated native project, with the same
SPM cache/destination and validated package resolution as Flutter's SDK.
The real Flutter test/build, callbacks and strict capture verifier still run.
"""
from __future__ import annotations

import json
import os
from pathlib import Path
import platform
from queue import Empty, Queue
import re
import shlex
import signal
import subprocess
from threading import Thread
import time
import uuid

SETTINGS_ERROR = 'No Xcode build settings have been found. Please check possible errors above.'
LOADING_ERROR = 'Unable to start the app on the device.'
SCENARIO_MARKERS = ('JOURNAL_DART_STARTED', 'Каталог экранов Journal',
                    'Пак Journal · landscape', 'Полный каталог вариантов главной Journal')
BUILD_MARKERS = ('Running Xcode build', 'Xcode build done')
ANSI = re.compile(r'\x1b\[[0-?]*[ -/]*[@-~]')
NATIVE_STEP_TIMEOUT = 300
REVIEWED_FLUTTER = "3.50.3"


class LaunchTimeout(TimeoutError):
    """Existing fresh-phone retry: a completed Xcode build with no Dart activity."""


class MotionStepTimeout(TimeoutError):
    """The actual integrated test did not complete its announced native step."""


class BuildSettingsFailure(subprocess.CalledProcessError):
    """The exact pre-build Flutter settings/launch failure, not a test assertion."""


class OutputState:
    def __init__(self):
        self.settings = False
        self.loading_error = False
        self.build = False
        self.scenario = False
        self.failure = False

    def observe(self, text):
        line = ANSI.sub('', text).strip()
        self.settings |= line == SETTINGS_ERROR
        self.loading_error |= LOADING_ERROR in line
        self.build |= any(marker in line for marker in BUILD_MARKERS)
        self.scenario |= any(marker in line for marker in SCENARIO_MARKERS)
        self.failure |= (('[E]' in line and 'loading ' not in line) or
                         any(marker in line for marker in ('EXCEPTION CAUGHT', 'TestFailure', 'Expected:',
                                                          'Actual:', 'Test failed.', 'Error:', 'error:')))

    def retryable(self, code, pristine):
        return (code == 1 and self.settings and self.loading_error and not self.build
                and not self.scenario and not self.failure and pristine())


def stop_process(process, *, force_group=False):
    """Stop only a session launched by this module; confirm group quiescence.

    Waiting for the Flutter/Xcode leader alone races its children releasing
    build.db. A finished (reaped) leader no longer reserves its numeric PID:
    never signal that group again. Read only PGID and state during teardown.
    """
    if not force_group and process.returncode is not None:
        return
    deadline = time.monotonic() + 10

    def remaining():
        left = deadline - time.monotonic()
        if left <= 0:
            raise RuntimeError(f'Cannot confirm exit of process group {process.pid}')
        return left

    if process.returncode is None:
        # Do not call poll() before the signal: that can reap the leader.
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        try:
            process.wait(timeout=remaining())
        except subprocess.TimeoutExpired as exc:
            raise RuntimeError(f'Leader of process group {process.pid} did not exit') from exc
    # SIGKILL is asynchronous. Once the leader is reaped, its own children
    # can still be exiting; zombies hold no files and need not be reaped by us.
    while True:
        try:
            rows = subprocess.check_output(['ps','-ax','-o','pgid=','-o','stat='],
                                           text=True, timeout=remaining()).splitlines()
            states = [row.split() for row in rows if row.strip()]
            if not states or any(len(row)!=2 or not row[0].isdecimal() for row in states):
                raise ValueError('Malformed process state snapshot')
        except (OSError, ValueError, subprocess.SubprocessError) as exc:
            raise RuntimeError(f'Cannot inspect process group {process.pid}') from exc
        if not any(int(group)==process.pid and not state.startswith('Z') for group,state in states):
            return
        time.sleep(min(.05, remaining()))


def run_capture(command, app, log, *, launch_timeout=180, total_timeout=6000,
                pristine=lambda: True, motion_step_timeout=None, motion_steps=None):
    """Capture the real command's output and retain the prior launch watchdog."""
    if motion_steps is not None:
        motion_steps = tuple(motion_steps)
        if not motion_step_timeout or not motion_steps or len(set(motion_steps)) != len(motion_steps):
            raise ValueError('Expected unique ordered native motion steps and a deadline')
    messages = Queue()
    state = OutputState()
    with log.open('w', encoding='utf-8') as trace:
        # Popen.__exit__ waits without a deadline. Use the bounded teardown
        # below instead, including on an unresponsive native host.
        process = subprocess.Popen(command, cwd=app, stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT, text=True, errors='replace', start_new_session=True)
        teardown_started = False

        def read():
            for line in process.stdout:
                messages.put(line)
            messages.put(None)

        reader = Thread(target=read, daemon=True)
        reader.start()
        deadline = time.monotonic() + total_timeout
        launch = None
        motion_step = None
        motion_deadline = None
        motion_index = 0
        started = False
        try:
            while True:
                now = time.monotonic()
                if now >= deadline:
                    raise subprocess.TimeoutExpired(command, total_timeout)
                if motion_step is not None and now >= motion_deadline:
                    raise MotionStepTimeout(f'Native motion step did not finish: {motion_step}; see {log}')
                if launch is not None and not pristine():
                    # Even a rejected native callback is real application activity.
                    started = True
                    launch = None
                if launch is not None and now >= launch and process.poll() is None:
                    raise LaunchTimeout(f'No Dart event or callback after Xcode. See {log}')
                try:
                    line = messages.get(timeout=.1)
                except Empty:
                    continue
                if line is None:
                    break
                print(line, end='', flush=True)
                trace.write(line)
                trace.flush()
                state.observe(line)
                if motion_step_timeout is not None:
                    marker = re.fullmatch(r'JOURNAL_MOTION_STEP_(BEGIN|END) ([a-z0-9/-]+)',
                                          ANSI.sub('',line).strip())
                    if marker:
                        kind,name = marker.groups()
                        state.scenario = True
                        if kind == 'BEGIN':
                            if motion_step is not None:
                                raise RuntimeError(f'Native motion step overlapped: {motion_step}, {name}')
                            if motion_steps is not None and (motion_index >= len(motion_steps) or
                                                                name != motion_steps[motion_index]):
                                raise RuntimeError(f'Native motion step began out of order: {name}')
                            motion_step = name
                            motion_deadline = time.monotonic() + motion_step_timeout
                        else:
                            if motion_step != name:
                                raise RuntimeError(f'Native motion step ended out of order: {name}')
                            motion_step = motion_deadline = None
                            motion_index += 1
                if state.scenario or any(marker in line for marker in ('[E]', 'Error:', 'Test failed')):
                    started = True
                    launch = None
                if launch_timeout is not None and not started and launch is None and 'Xcode build done' in line:
                    launch = time.monotonic() + launch_timeout
            code = process.wait(timeout=max(0, deadline-time.monotonic()))
            if code:
                if state.retryable(code, pristine):
                    raise BuildSettingsFailure(code, command)
                raise subprocess.CalledProcessError(code, command)
            if motion_step is not None:
                raise RuntimeError(f'Native motion step missing completion: {motion_step}')
            if motion_steps is not None and motion_index != len(motion_steps):
                raise RuntimeError(f'Native motion step missing: {motion_steps[motion_index]}')
        except (LaunchTimeout, MotionStepTimeout, subprocess.SubprocessError):
            # A reaped leader may have surviving Xcode workers. Never retry
            # unless the original group is confirmed inactive.
            teardown_started = True
            stop_process(process, force_group=True)
            raise
        finally:
            try:
                if not teardown_started:
                    stop_process(process)
            finally:
                reader.join(timeout=3)
                # Closing a pipe while the reader is blocked can itself hang,
                # e.g. if an escaped host worker inherited its write end.
                if reader.is_alive():
                    raise RuntimeError('Native capture output pipe did not close after teardown')
                process.stdout.close()


def reviewed_sdk(app):
    """The command/cache contract is verified against this pinned Flutter SDK."""
    try:
        return json.loads((Path(app) / '.fvmrc').read_text()).get('flutter') == REVIEWED_FLUTTER
    except (OSError, ValueError, AttributeError):
        return False


def project_ready(app):
    """Only a generated Flutter SPM project may be prewarmed; no source edit."""
    app = Path(app)
    project = app / 'ios/Runner.xcodeproj/project.pbxproj'
    manifest = app / 'ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage/Package.swift'
    config = app / 'ios/Flutter/Generated.xcconfig'
    return (project.is_file() and manifest.is_file() and config.is_file() and not project.is_symlink()
            and not manifest.is_symlink() and not config.is_symlink() and config.stat().st_size > 0
            and 'FlutterGeneratedPluginSwiftPackage' in project.read_text()
            and 'FlutterGeneratedPluginSwiftPackage' in manifest.read_text())


def xcode_commands(app, device, machine, environment):
    """Mirror pinned SDK xcodeproj.dart, including its validated prefetch.

    Its settings query skips re-validation *after* the separate validated
    package resolution. The unchanged actual Flutter build validates again.
    """
    app = Path(app).resolve()
    if str(uuid.UUID(device)).lower() != device.lower():
        raise ValueError('Expected exact simulator UUID')
    if machine == 'arm64':
        prefix = ['/usr/bin/arch', '-arm64e', 'xcrun']
    elif machine == 'x86_64':
        prefix = ['xcrun']
    else:
        raise ValueError('Unsupported native runner architecture')
    build = app / 'build/ios'
    project = app / 'ios/Runner.xcodeproj'
    base = [*prefix, 'xcodebuild', '-clonedSourcePackagesDirPath', str(build / 'SourcePackages')]
    resolve = [*base, '-resolvePackageDependencies']
    variables = [f'{key.removeprefix("FLUTTER_XCODE_")}={value}' for key, value in environment.items()
                 if key.startswith('FLUTTER_XCODE_')]
    settings = [*base, '-skipPackagePluginValidation', '-skipPackageSignatureValidation',
                '-project', str(project), '-scheme', 'Runner', '-configuration', 'Debug',
                '-sdk', 'iphonesimulator', '-destination', f'id={device}', '-showBuildSettings',
                f'BUILD_DIR={build}', *variables]
    return ((resolve, app / 'ios'), (settings, project))


def verified_settings(text):
    """A positive Runner debug/simulator receipt, not a zero exit with no settings."""
    runner = False
    runner_sections = 0
    values = {}
    for line in text.splitlines():
        head = re.fullmatch(r'\s*Build settings for action \S+ and target "?([^":]+)"?:\s*', line)
        if head:
            runner = head.group(1).strip() == 'Runner'
            runner_sections += int(runner)
        elif runner:
            setting = re.fullmatch(r'\s*([A-Z0-9_]+)\s*=\s*(.*?)\s*', line)
            if setting:
                values[setting.group(1)] = setting.group(2)
    if (runner_sections != 1 or values.get('CONFIGURATION') != 'Debug' or values.get('PLATFORM_NAME') != 'iphonesimulator'
            or values.get('PRODUCT_BUNDLE_IDENTIFIER') != 'eugggeneee.journal'
            or not Path(values.get('TARGET_BUILD_DIR', '')).is_absolute()):
        raise ValueError('Missing actual Runner Debug iphonesimulator build settings')
    return values


def run_native_command(command, cwd, log, timeout):
    # Do not expose arbitrary FLUTTER_XCODE_* values in the command caption.
    variables = {key.removeprefix('FLUTTER_XCODE_') for key in os.environ if key.startswith('FLUTTER_XCODE_')}
    display = [f'{arg.split("=", 1)[0]}=<build-setting>' if '=' in arg and arg.split('=', 1)[0] in variables else arg
               for arg in command]
    print(f'Prewarm ({timeout:.0f}s maximum): {shlex.join(display)}', flush=True)
    with log.open('w', encoding='utf-8') as trace:
        process = subprocess.Popen(command, cwd=cwd, stdout=trace, stderr=subprocess.STDOUT,
                                   start_new_session=True)
        teardown_started = False
        try:
            code = process.wait(timeout=timeout)
            if code:
                raise subprocess.CalledProcessError(code, command)
        except (subprocess.TimeoutExpired, subprocess.CalledProcessError):
            teardown_started = True
            stop_process(process, force_group=True)
            # Keep full diagnostic output on disk and surface the real Xcode error.
            print(log.read_text(encoding='utf-8', errors='replace')[-24000:], flush=True)
            raise
        finally:
            if not teardown_started:
                stop_process(process)
    return log.read_text(encoding='utf-8', errors='replace')


def prewarm(app, device, log, remaining):
    if not project_ready(app):
        raise ValueError('Generated Flutter SPM project is not ready for settings prewarm')
    if platform.system() != 'Darwin':
        raise ValueError('Xcode prewarm requires a native macOS runner')
    commands = xcode_commands(app, device, platform.machine(), os.environ)
    for label, (command, cwd) in zip(('resolve', 'settings'), commands, strict=True):
        path = log.with_name(f'{log.stem}-{label}.log')
        output = run_native_command(command, cwd, path, min(NATIVE_STEP_TIMEOUT, remaining()))
        if label == 'settings':
            try:
                verified_settings(output)
            except ValueError:
                print(output[-24000:], flush=True)
                raise
    print('Validated packages and actual Runner Debug iphonesimulator settings.', flush=True)


def guarded_capture(command, app, log, device, *, pristine, launch_timeout=None,
                    total_timeout=3600, allow_recovery=True, motion_step_timeout=None, motion_steps=None):
    """One ordinary native test; at most one exact pre-build settings recovery."""
    deadline = time.monotonic() + total_timeout

    def remaining():
        left = deadline - time.monotonic()
        if left <= 0:
            raise subprocess.TimeoutExpired(command, total_timeout)
        return left

    def warm(suffix):
        if not pristine():
            raise ValueError('Application evidence exists; settings recovery is forbidden')
        prewarm(app, device, log.with_name(f'{log.stem}-{suffix}.log'), remaining)
        if not pristine():
            raise ValueError('Application started during settings prewarm')

    eligible = reviewed_sdk(app)
    if eligible and project_ready(app):
        warm('initial')
    elif eligible:
        print('Flutter must first generate the native SPM project; deferring prewarm.', flush=True)
    extra = {} if motion_step_timeout is None else dict(motion_step_timeout=motion_step_timeout)
    if motion_steps is not None:
        extra['motion_steps'] = motion_steps
    try:
        return run_capture(command, app, log, launch_timeout=launch_timeout,
                           total_timeout=remaining(), pristine=pristine, **extra)
    except BuildSettingsFailure:
        if not eligible or not allow_recovery or not pristine():
            raise
        print('Exact pre-build settings failure, no app/callback: one validated prewarm and verbose retry.', flush=True)
        warm('recovery')
        # Only the logging flag changes. Source, simulator, test target and
        # all Dart defines remain byte-identical; a second failure is final.
        verbose = [command[0], '--verbose', *command[1:]]
        return run_capture(verbose, app, log.with_name(f'{log.stem}-retry.log'),
                           launch_timeout=launch_timeout, total_timeout=remaining(), pristine=pristine, **extra)
