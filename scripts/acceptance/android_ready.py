"""Check a freshly booted API 36 test AVD before starting an install."""
import argparse
import os
import re
import subprocess
import time

# Pixel 6 job 163773887661 reported boot completed during KeyguardService
# startup, then System UI timed out after 20,026 ms. Observe a service
# timeout window with the launcher in front, not just sys.boot_completed.
STABLE_SECONDS = 21
LAUNCHER = re.compile(r'\b(com\.google\.android\.apps\.nexuslauncher|com\.android\.launcher3)/')


def capacity(read, expected):
    # The action writes hw.cpu.ncore and hw.ramSize before cold boot. Check
    # the live guest too: the older implicit 2-core/2560M phone did not
    # complete a stock Google process's startup (99% CPU busy).
    online = read('cat','/sys/devices/system/cpu/online')
    mem = read('cat','/proc/meminfo')
    actual = re.search(r'(?m)^MemTotal:\s+([0-9]+)\s+kB$', mem)
    if expected != 3 or online != '0-2' or not actual or int(actual[1]) < 3*1024*1024:
        raise RuntimeError(f'Unexpected live AVD capacity: online={online!r}, MemTotal={actual and actual[1]} KiB')
    if 'package:eugggeneee.journal' in read('pm','list','packages','eugggeneee.journal').splitlines():
        raise RuntimeError('Expected empty Journal install before native probe')
    print(f'Cold guest verified: CPUs {online}, usable RAM {actual[1]} KiB, Journal absent')
    return int(actual[1])


def wait(read, now=time.monotonic, sleep=time.sleep):
    end = now() + 90
    since = last = None
    while now() < end:
        boot = read('getprop', 'sys.boot_completed')
        focus = [s for s in read('dumpsys', 'window', 'displays').splitlines() if 'mCurrentFocus=' in s]
        errors = read('logcat', '-b', 'events', '-d', '-s', 'am_anr')
        if any('Application Not Responding' in s for s in focus) or re.search(
                r'\bam_anr\s*:', errors):
            raise RuntimeError('ANR during AVD startup; preserve diagnostics, do not dismiss')
        active = LAUNCHER.search(focus[0]) if boot == '1' and len(focus) == 1 else None
        key = active[1] if active else None
        stamp = now()
        if key != last:
            since = stamp
            last = key
        if key and stamp - since >= STABLE_SECONDS and stamp <= end:
            print(f'AVD foreground {key} observed for {stamp-since:.2f}s without ANR')
            return
        sleep(3)
    raise TimeoutError('No stable launcher before widget install')


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--serial')
    args = parser.parse_args(argv)
    adb = ['adb']
    if args.serial is not None:
        if not re.fullmatch(r'emulator-\d+',args.serial):
            parser.error('Expected a disposable emulator serial')
        adb += ['-s',args.serial]

    def shell(*args):
        return subprocess.check_output([*adb,'shell',*args],text=True,timeout=8).strip()

    if shell('getprop','ro.kernel.qemu') != '1' and shell('getprop','ro.boot.qemu') != '1':
        raise RuntimeError('Expected emulator')
    wait(shell)
    if 'JOURNAL_AVD_CORES' in os.environ:
        capacity(shell,int(os.environ['JOURNAL_AVD_CORES']))


if __name__ == '__main__':
    main()
