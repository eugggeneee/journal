"""One isolated first-launch retry for beta.27's observed Flutter VM timeout.

Never change the immutable Flutter SDK, recipe, test fixture, app, or native
proof. A second attempt uses a new simulator and Flutter's documented
--no-dds option; no callback, case, frame, or installed receipt may exist.
"""
from __future__ import annotations

from contextlib import contextmanager
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import time

import app_ios_phase_recovery as phase_capture

ANSI = re.compile(r'\x1b\[[0-?]*[ -/]*[@-~]')
CONNECT_TIMEOUT = 'Connecting to the VM Service timed out.'
MIN_RETRY_SECONDS = 12 * 60


def launch_failure(error, command, log, app, pristine):
    if (type(error) is not subprocess.CalledProcessError or error.returncode != 1
            or error.cmd != command or not pristine()
            or command[:3] != ['flutter', 'test', '--no-pub']
            or command[-1] != 'integration_test/journal_screens_test.dart'
            or not log.is_file() or log.is_symlink()):
        return False
    target = str(app / command[-1])
    lines = [ANSI.sub('', line).strip() for line in log.read_text(
        encoding='utf-8', errors='strict').splitlines()]
    # Flutter's expanded reporter must still be in its single loading test.
    # Require the exact connect timeout + integration_test_device stack, not
    # a Flutter test assertion, app crash, arbitrary timeout or missing log.
    events = [line for line in lines if re.match(r'^\d+:\d+(?::\d+)? +\+', line)]
    expected = [
        f'00:00 +0: loading {target}',
        f'00:00 +0 -1: loading {target} [E]',
        '00:00 +0 -1: Some tests failed.',
    ]
    error_line = f'Failed to load "{target}": {CONNECT_TIMEOUT}'
    build = [i for i,line in enumerate(lines) if re.fullmatch(r'Xcode build done\. +[0-9.]+s',line)]
    if (events != expected or lines.count(error_line) != 1 or len(build) != 1
            or not lines.index(expected[0]) < build[0] < lines.index(expected[1]) < lines.index(error_line)
            or not any('integration_test_device.dart 105:28' in line and 'IntegrationTestTestDevice.start' in line
                       for line in lines)
            or not any('integration_test_device.dart 99:9' in line and 'IntegrationTestTestDevice.start' in line
                       for line in lines)):
        return False
    forbidden=('JOURNAL_DART_STARTED','Каталог экранов Journal','Пак Journal · landscape',
               'Полный каталог вариантов главной Journal','EXCEPTION CAUGHT','TestFailure',
               'Expected:','Actual:','Finding the correct isolate with the integration test service extension')
    return (not any(marker in line for marker in forbidden for line in lines)
            and [line for line in lines if '[E]' in line] == [expected[1]]
            and not any(re.search(r'\b(?:Error|error):',line) for line in lines)
            and pristine())


def deleted_device(udid):
    inventory=json.loads(subprocess.check_output(
        ['xcrun','simctl','list','devices','--json'], text=True, timeout=30))
    return not any(device.get('udid','').lower() == udid.lower()
                   for entries in inventory['devices'].values() for device in entries)


def verify_runner():
    if platform.system() != 'Darwin' or platform.machine() != 'arm64' or os.environ.get('RUNNER_ARCH') != 'ARM64' or os.environ.get('GITHUB_RUN_ATTEMPT') != '1':
        raise ValueError('Expected native macos-26 ARM64 runner')
    inventory=json.loads(subprocess.check_output(
        ['xcrun','simctl','list','--json'], text=True, timeout=60))
    matches=[runtime for runtime in inventory['runtimes']
             if runtime.get('identifier')=='com.apple.CoreSimulator.SimRuntime.iOS-26-2'
             and runtime.get('version')=='26.2' and runtime.get('isAvailable')
             and any(device.get('name')=='iPhone 17' for device in runtime.get('supportedDeviceTypes',[]))]
    if len(matches) != 1:
        raise ValueError('Exact available iPhone17/iOS26.2 native profile not found')
    print('Verified actual ARM64 native host and exact iPhone17/iOS26.2 simulator inventory.',flush=True)


def install_retry(original_install):
    @contextmanager
    def install(record, supervisor, state, phase, global_deadline, *, clock=time.monotonic):
        # The observed failure was first weekday loading. Never retry a later
        # phase after any earlier application scenario has executed.
        with original_install(record, supervisor, state, phase, global_deadline, clock=clock):
            if phase != 'weekday':
                yield
                return
            deadline=min(global_deadline, clock()+phase_capture.spm.PHASE_BUDGETS[phase])
            original_capture=record.capture
            original_guard=record.guarded_capture
            attempts=[]
            retry=False

            def guard(command,app,log,device,*,pristine,**kwargs):
                if not pristine():
                    raise ValueError('Unexpected callback or frame before native launch')
                attempts.append((command,app,log,device,pristine))
                if retry:
                    first_command=attempts[0][0]
                    if (len(attempts)!=2 or device==attempts[0][3]
                            or command[:4]!=first_command[:4] or command[5:]!=first_command[5:]):
                        raise ValueError('Retry command or native device identity changed unexpectedly')
                    command=[*command[:2],'--no-dds',*command[2:]]
                    log=log.with_name(log.stem+'-no-dds.log')
                return original_guard(command,app,log,device,pristine=pristine,**kwargs)

            def capture(app,output,*args,**kwargs):
                nonlocal retry
                try:
                    return original_capture(app,output,*args,**kwargs)
                except subprocess.CalledProcessError as error:
                    if retry or len(attempts)!=1 or deadline-clock() < MIN_RETRY_SECONDS:
                        raise
                    command,observed_app,log,device,pristine=attempts[0]
                    receipt=Path(os.environ['JOURNAL_APP_DEVICE_RECEIPT'])
                    if (observed_app!=app or not launch_failure(error,command,log,app,pristine)
                            or receipt.exists() or receipt.is_symlink()
                            or set(output.iterdir())!={output/'device.json'}
                            or not (output/'device.json').is_file() or (output/'device.json').is_symlink()
                            or not deleted_device(device) or not pristine()
                            or receipt.exists() or deadline-clock() < MIN_RETRY_SECONDS):
                        raise
                    # The immutable recorder's cleanup has shut down/deleted
                    # the original device and closed callback server. Preserve
                    # its profile metadata outside the sealed evidence tree.
                    failed=output.with_name(output.name+'-failed-launch')
                    if failed.exists():
                        raise ValueError('Previous launch evidence already exists')
                    output.rename(failed)
                    retry=True
                    print('Exact first VM-connect failure; no scenario, callback, receipt or PNG. '
                          'One fresh native simulator; retry using Flutter --no-dds.',flush=True)
                    return original_capture(app,output,*args,**kwargs)

            record.capture=capture
            record.guarded_capture=guard
            try:
                yield
            finally:
                record.capture=original_capture
                record.guarded_capture=original_guard
    return install


def main():
    verify_runner()
    original=phase_capture.spm.install_guard
    try:
        phase_capture.spm.install_guard=install_retry(original)
        phase_capture.main()
    finally:
        phase_capture.spm.install_guard=original


if __name__=='__main__':
    main()
