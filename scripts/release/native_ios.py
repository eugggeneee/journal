"""Direct native launch of the exact prebuilt debug lifecycle probe on a fresh Simulator.

Flutter 3.50.3 / 493b58a7f990b9f69491a0116208c713946ece77's IOSSimulator.startApp
already installs and starts a prebuilt app through simctl. Its debug branch also
waits for VM-service discovery, even though this probe needs only its actual
native app receipt. Keep the same engine flags, no debugger attachment or retry.
"""
from dataclasses import dataclass
import hashlib
import os
from pathlib import Path
import plistlib
import re
import stat
import subprocess
import time

PACKAGE = 'eugggeneee.journal'
UUID = r'[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}'
INSTALL_LAUNCH_SECONDS = 300
MAX_RECEIPT_BYTES = 64 * 1024
# Flutter's pinned DebuggingOptions.getIOSLaunchArguments for a debug
# Simulator run with --no-publish-port and default profiling/checked mode.
DEBUG_ARGS = ('--enable-dart-profiling','--disable-vm-service-publication',
              '--enable-checked-mode','--verify-entry-points')
KERNEL = 'Frameworks/App.framework/flutter_assets/kernel_blob.bin'


def disposable_udid(value):
    if not isinstance(value,str) or not re.fullmatch(UUID,value):
        raise ValueError('Expected exact disposable Simulator UDID')
    return value


def expected_build(stage):
    if stage not in ('baseline','upgrade','clean'):
        raise ValueError('Invalid Apple lifecycle stage')
    return '1' if stage == 'baseline' else '2'


def bundle_file(bundle, name):
    path = (bundle/name).resolve(strict=True)
    if not path.is_relative_to(bundle) or not path.is_file() or path.stat().st_size <= 0:
        raise ValueError('Missing regular prebuilt Apple bundle file: '+name)
    return path


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream,'sha256').hexdigest()


def bundle_identity(bundle, stage):
    """Prove this is the exact debug Simulator bundle, not another app or a stale build."""
    if bundle.is_symlink():
        raise ValueError('Apple bundle cannot be a symlink')
    bundle = bundle.resolve(strict=True)
    if not bundle.is_dir() or bundle.name != 'Runner.app':
        raise ValueError('Missing exact prebuilt Runner.app')
    info_path = bundle_file(bundle,'Info.plist')
    if info_path.stat().st_size > 1024*1024:
        raise ValueError('Oversized Apple bundle Info.plist')
    with info_path.open('rb') as stream:
        info = plistlib.load(stream)
    if (info.get('CFBundleIdentifier') != PACKAGE or info.get('CFBundleExecutable') != 'Runner' or
            info.get('CFBundleVersion') != expected_build(stage) or
            info.get('CFBundleSupportedPlatforms') != ['iPhoneSimulator']):
        raise ValueError('Wrong Apple native bundle identity for '+stage)
    runner = bundle_file(bundle,'Runner')
    kernel = bundle_file(bundle,KERNEL)
    return {'bundleID':PACKAGE,'nativeVersion':info['CFBundleVersion'],
            'executable':'Runner','platform':'iPhoneSimulator',
            'runnerSHA256':digest(runner),'kernelSHA256':digest(kernel),
            'infoSHA256':digest(info_path)}


def device_container(value, udid, kind):
    """Only use an authoritative path inside this exact disposable device."""
    disposable_udid(udid)
    raw = Path(value)
    if not raw.is_absolute() or raw.is_symlink() or kind not in ('app','data'):
        raise ValueError('Unexpected Simulator app container path')
    path = raw.resolve(strict=True)
    if not path.is_dir():
        raise ValueError('Simulator app container is not a directory')
    parts = path.parts
    matches = [i for i,p in enumerate(parts) if p.lower()==udid.lower()]
    if len(matches) != 1:
        raise ValueError('Simulator app container belongs to a different device')
    i = matches[0]
    suffix = parts[i+1:]
    container_type = 'Bundle' if kind=='app' else 'Data'
    expected_size = 6 if kind=='app' else 5
    if (i < 2 or parts[i-2:i] != ('CoreSimulator','Devices') or len(suffix) != expected_size or
            suffix[:4] != ('data','Containers',container_type,'Application') or
            not re.fullmatch(UUID,suffix[4]) or (kind=='app' and suffix[5]!='Runner.app')):
        raise ValueError('Unexpected exact Simulator app/data container layout')
    return path


def marker_name(nonce, stage):
    expected_build(stage)
    if not re.fullmatch(r'[0-9]+-[0-9]+',nonce):
        raise ValueError('Invalid Apple lifecycle receipt nonce')
    return f'journal-native-{nonce}-{stage}.json'


def require_new_marker(container, filename):
    tmp = container/'tmp'
    if tmp.is_symlink() or (tmp.exists() and not tmp.is_dir()):
        raise ValueError('Unsafe Simulator receipt directory')
    for name in (filename,filename+'.tmp'):
        if os.path.lexists(tmp/name):
            raise ValueError('Apple lifecycle receipt existed before actual launch')


def read_marker(container, filename):
    """Open only the exact synthetic marker in the validated app data container."""
    if not re.fullmatch(r'journal-native-[0-9]+-[0-9]+-(?:baseline|upgrade|clean)\.json',filename):
        raise ValueError('Invalid native receipt filename')
    # Use directory-relative no-follow opens; never read paths from app output
    # or a symlink, and never search unrelated files in the sandbox.
    try:
        parent = os.open(container/'tmp',os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW)
    except FileNotFoundError:
        return None
    try:
        try:
            fd = os.open(filename,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK,dir_fd=parent)
        except FileNotFoundError:
            return None
        with os.fdopen(fd,'rb') as stream:
            info = os.fstat(stream.fileno())
            if not stat.S_ISREG(info.st_mode) or info.st_size > MAX_RECEIPT_BYTES:
                raise ValueError('Invalid native receipt file')
            data = stream.read(MAX_RECEIPT_BYTES+1)
            if len(data)>MAX_RECEIPT_BYTES:
                raise ValueError('Oversized native receipt file')
            return data.decode('utf-8')
    finally:
        os.close(parent)


@dataclass(frozen=True)
class AppleLaunch:
    udid: str
    data_container: Path
    identity: dict
    pid: int
    stage: str

    def receipt(self):
        # Do not publish host paths or sandbox contents, just exact observed identity.
        return {'method':'simctl install and launch prebuilt debug probe',
                'device':self.udid,'pid':self.pid,'installed':self.identity,
                'launchArguments':list(DEBUG_ARGS)}


def launch_prebuilt(run,udid,app,stage,nonce,*,previous=None,clock=time.monotonic):
    """Single native install+launch, bounded by the previous 300s Flutter budget.

    No uninstall or rebuild, no second launch after a failure, no synthetic
    lifecycle result. The Dart probe must subsequently supply its own receipt.
    """
    disposable_udid(udid)
    filename = marker_name(nonce,stage)
    if ((stage=='upgrade' and (not isinstance(previous,AppleLaunch) or previous.stage!='baseline' or previous.udid!=udid)) or
            (stage!='upgrade' and previous is not None)):
        raise ValueError('Unexpected Apple lifecycle predecessor')
    deadline = clock()+INSTALL_LAUNCH_SECONDS

    def remaining():
        budget = min(INSTALL_LAUNCH_SECONDS,deadline-clock())
        if budget<=0:
            raise TimeoutError('Apple native install/launch deadline exceeded in '+stage)
        return budget

    def command(action,*args,cap=INSTALL_LAUNCH_SECONDS):
        budget = min(cap,remaining())
        started = clock()
        print(f'Apple {stage}: simctl {action} started (budget {budget:.3f}s)',flush=True)
        try:
            result = run('xcrun','simctl',action,udid,*args,timeout=budget)
        except (OSError,subprocess.SubprocessError) as error:
            output=getattr(error,'stdout',None) or getattr(error,'output',None) or ''
            if isinstance(output,str): output=output.encode('utf-8',errors='replace')
            print(f'Apple {stage}: simctl {action} failed after {clock()-started:.3f}s; '
                  f'captured stdout {len(output)} B SHA256 {hashlib.sha256(output).hexdigest()}',flush=True)
            if output:
                # Only this scoped synthetic device command, not app/host logs.
                print('Partial scoped simctl stdout (first 2048 bytes): '+repr(output[:2048].decode('utf-8',errors='replace')),flush=True)
            raise
        remaining()
        print(f'Apple {stage}: simctl {action} completed in {clock()-started:.3f}s',flush=True)
        return result

    expected = bundle_identity(app,stage)
    remaining()
    if previous is not None:
        # Demonstrate the baseline still exists before upgrading; do not erase
        # old state to repair a failed upgrade. Actual Dart sentinel/data checks
        # remain mandatory even if the OS relocates the data container.
        prior_bundle = device_container(command('get_app_container',PACKAGE,'app',cap=60),udid,'app')
        if bundle_identity(prior_bundle,'baseline') != previous.identity:
            raise ValueError('Native baseline changed before upgrade')
    command('install',str(app.resolve(strict=True)))
    installed = device_container(command('get_app_container',PACKAGE,'app',cap=60),udid,'app')
    identity = bundle_identity(installed,stage)
    if identity!=expected:
        raise ValueError('Installed native Apple bundle differs from its prebuilt source')
    print(f'Apple {stage}: verified installed build {identity["nativeVersion"]}, '
          f'Runner SHA256 {identity["runnerSHA256"]}, kernel SHA256 {identity["kernelSHA256"]}',flush=True)
    container = device_container(command('get_app_container',PACKAGE,'data',cap=60),udid,'data')
    require_new_marker(container,filename)
    result=command('launch',PACKAGE,*DEBUG_ARGS)
    matched=re.fullmatch(re.escape(PACKAGE)+r': ([1-9][0-9]*)',result)
    if not matched:
        raise ValueError('Unexpected actual Simulator launch process identity')
    remaining()
    pid=int(matched[1])
    print(f'Apple {stage}: actual launched PID {pid}; waiting for the independent app receipt.',flush=True)
    return AppleLaunch(udid,container,identity,pid,stage)
