"""Use the documented direct Flutter VM connection for the final Intel capture.

The historical Intel job built successfully but failed at the VM connection
before any test could start. Since building used nearly the entire weekday
budget, bypass DDS (not the VM service or test assertions) at the initial
launch of each independent native phase. No application-phase retry is added.
"""
from __future__ import annotations

from contextlib import contextmanager
import json
import os
import platform
import subprocess
import time

import app_ios_phase_recovery as phase_capture

# The prior cold Intel launch spent 60m39s before connecting, while the
# prior real weekday scenario took roughly another 11m of wall-clock time.
# Keep fixed finite native limits and leave 30m for setup/sealing/upload.
PHASE_SECONDS={'weekday':90*60,'saturday':45*60,'sunday':45*60}
GLOBAL_SECONDS=160*60
WORKFLOW_MINUTES=190


def verify_runner():
    if (platform.system()!='Darwin' or platform.machine()!='x86_64'
            or os.environ.get('RUNNER_ARCH')!='X64' or os.environ.get('GITHUB_RUN_ATTEMPT')!='1'):
        raise ValueError('Expected native macos-26-intel X64 first-attempt runner')
    # The successful original Intel shards and earlier failed Intel launch
    # actually selected this Xcode. Refuse a silently different toolchain.
    version=subprocess.check_output(['xcodebuild','-version'],text=True,timeout=30).splitlines()
    if version!=['Xcode 26.3','Build version 17C529']:
        raise ValueError('Expected exact Xcode 26.3 build 17C529')
    inventory=json.loads(subprocess.check_output(
        ['xcrun','simctl','list','--json'],text=True,timeout=60))
    matches=[runtime for runtime in inventory['runtimes']
             if runtime.get('identifier')=='com.apple.CoreSimulator.SimRuntime.iOS-26-2'
             and runtime.get('version')=='26.2' and runtime.get('isAvailable')
             and any(device.get('name')=='iPhone 17' for device in runtime.get('supportedDeviceTypes',[]))]
    if len(matches)!=1:
        raise ValueError('Exact available iPhone17/iOS26.2 native profile not found')
    print('Verified actual Intel host, Xcode 26.3/17C529 and exact iPhone17/iOS26.2 simulator inventory.',flush=True)


def direct_command(command,device):
    if (command[:5]!=['flutter','test','--no-pub','-d',device]
            or command[-1]!='integration_test/journal_screens_test.dart'
            or any(arg in command for arg in ('--no-dds','--dds','--disable-dds'))):
        raise ValueError('Unexpected native Flutter command; do not change app/test inputs')
    # Flutter 3.50.3 exposes --no-dds directly; it still connects to its actual
    # VM service and requires the integration test service extension.
    return [*command[:2],'--no-dds',*command[2:]]


def install_direct(original_install):
    @contextmanager
    def install(record,supervisor,state,phase,global_deadline,*,clock=time.monotonic):
        # Preserve the existing SwiftPM and phase/global timeout supervisor,
        # exact clock, source, recorder callbacks and no-replay semantics.
        if phase not in PHASE_SECONDS:
            raise ValueError('Unknown Intel native phase')
        with original_install(record,supervisor,state,phase,global_deadline,clock=clock):
            original_guard=record.guarded_capture
            used=False

            def guard(command,app,log,device,*,pristine,**kwargs):
                nonlocal used
                if used or not pristine():
                    raise ValueError('Native phase already started; direct connection is not a replay')
                command=direct_command(command,device)
                if kwargs.get('total_timeout')!=3600:
                    raise ValueError('Unexpected original native invocation timeout')
                # The original SPM guard still intersects this ceiling with
                # its actual phase and global deadlines. No deadline reset.
                kwargs['total_timeout']=PHASE_SECONDS[phase]
                used=True
                print('Initial native '+phase+' launch with Flutter --no-dds; no application retry.',flush=True)
                return original_guard(command,app,log,device,pristine=pristine,**kwargs)
            try:
                record.guarded_capture=guard
                yield
            finally:
                record.guarded_capture=original_guard
    return install


def main():
    verify_runner()
    spm=phase_capture.spm
    original=spm.install_guard
    original_phases=spm.PHASE_BUDGETS
    original_global=spm.GLOBAL_CAPTURE_BUDGET
    try:
        # Only this disposable Intel capture receives longer watchdog limits;
        # immutable verifier/recipe/SPM bytes and other workflows stay intact.
        spm.PHASE_BUDGETS=dict(PHASE_SECONDS)
        spm.GLOBAL_CAPTURE_BUDGET=GLOBAL_SECONDS
        spm.install_guard=install_direct(original)
        phase_capture.main()
    finally:
        spm.install_guard=original
        spm.PHASE_BUDGETS=original_phases
        spm.GLOBAL_CAPTURE_BUDGET=original_global


if __name__=='__main__':
    main()
