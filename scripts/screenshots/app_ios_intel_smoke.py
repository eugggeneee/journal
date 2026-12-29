"""Bound the real beta.27 Intel portrait smoke without changing its evidence.

The legacy 300s SwiftPM deadline is below the measured successful 395s
Intel resolve. Reuse the reviewed exact-package guard and direct VM
transport, only in the disposable smoke recorder process. Never replay a
scenario or change the sealed smoke fixture, frames or native receipt.
"""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import platform
import subprocess
import time

import app_ios_spm_guard as spm
from app_ios_intel_direct import direct_command
from app_ios_crosspool import Scoped, bounded, ready
from app_ios_phase_recovery import SOURCE, TAG

RUNNER = 'macos-26-intel'
# screenshots.yml has a fixed 105-minute outer job, including checkout/setup.
# Give this disposable wrapper <=80m plus bounded cleanup, and the actual
# recorder <=70m including simulator boot, prewarm, build and test.
WRAPPER_SECONDS = 80 * 60
RECORDER_SECONDS = 70 * 60


def selected(smoke, profile):
    return (smoke and profile == 'portrait' and os.environ.get('CAPTURE_RUNNER') == RUNNER
            and os.environ.get('TAG') == TAG)


def verify_context(app, output):
    if (not selected(os.environ.get('SMOKE') == 'true', os.environ.get('CAPTURE_PROFILE'))
            or os.environ.get('SOURCE_SHA') != SOURCE
            or platform.system() != 'Darwin' or platform.machine() != 'x86_64'
            or os.environ.get('RUNNER_ARCH') != 'X64'):
        raise ValueError('Expected exact released beta.27 Intel portrait smoke')
    receipt = os.environ.get('JOURNAL_APP_DEVICE_RECEIPT')
    if (not receipt or Path(receipt).resolve() != output.parent.parent/'ios-session-receipt.json'
            or Path(receipt).exists() or Path(receipt).is_symlink()
            or output.exists() or output.is_symlink()):
        raise ValueError('Expected a fresh original native smoke session/receipt path')
    actual = subprocess.check_output(['git', '-C', str(app), 'rev-parse', 'HEAD'],
                                     timeout=30, text=True).strip()
    if actual != SOURCE:
        raise ValueError('Wrong released smoke source')
    ver = bounded(['xcodebuild', '-version'], timeout=60, text=True,
                  stdout=subprocess.PIPE, check=True).stdout.splitlines()
    if ver != ['Xcode 26.3', 'Build version 17C529']:
        raise ValueError('Expected exact Xcode 26.3 build 17C529')


def capture(app, output, *, clock=time.monotonic):
    import record
    import app_ios_evidence as evidence
    import ios_capture_supervisor as supervisor

    started = clock()
    verify_context(app, output)
    if not supervisor.reviewed_sdk(app) or not supervisor.project_ready(app):
        raise ValueError('Expected exact generated Flutter 3.50.3 SwiftPM project')
    ready()
    deadline = min(started + WRAPPER_SECONDS, clock() + RECORDER_SECONDS)
    adapter = Scoped(deadline, clock)
    state = spm.PinState()
    old_record, old_evidence = record.subprocess, evidence.subprocess
    with spm.install_guard(record, supervisor, state, 'weekday', deadline, clock=clock):
        original_guard = record.guarded_capture
        used = False

        def guard(command, app, log, device, *, pristine, total_timeout, **kwargs):
            nonlocal used
            if used or not pristine() or total_timeout != 3600:
                raise ValueError('Unexpected or repeated native smoke invocation')
            command = direct_command(command, device)
            used = True
            print('Initial Intel smoke: Flutter --no-dds; no application replay.', flush=True)
            return original_guard(command, app, log, device, pristine=pristine,
                                  total_timeout=RECORDER_SECONDS, **kwargs)

        try:
            record.guarded_capture = guard
            record.subprocess = evidence.subprocess = adapter
            record.capture(app, output)
            if not used or clock() >= deadline:
                raise ValueError('Native smoke did not complete within its recorder budget')
        finally:
            record.guarded_capture = original_guard
            record.subprocess, evidence.subprocess = old_record, old_evidence


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('app', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    capture(args.app.resolve(), args.output.resolve())


if __name__ == '__main__':
    main()
