"""Bound the observed pre-build SwiftPM timeout without changing the app.

The tagged project is generated and has no historical Package.resolved.
Freeze the real generated lock at the first successful resolution (or
preserve an existing one), verify every checkout and reject any later drift.
No package version, reference, validation flag, source or runner is changed.
"""
from __future__ import annotations

from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import time
from urllib.parse import unquote, urlsplit

# Exact reviewed inventory: the original failed Xcode resolve logs and
# SHA-authenticated file_picker 10.3.10 iOS Swift manifest; its 4.3.9
# DKImagePickerController manifest also declares TOCropViewController.
# Do not silently bless new dependencies or claim a historical SPM lock.
REMOTES = {
    'dkimagepickercontroller': 'https://github.com/zhangao0086/dkimagepickercontroller',
    'dkcamera': 'https://github.com/zhangao0086/dkcamera',
    'dkphotogallery': 'https://github.com/zhangao0086/dkphotogallery',
    'sdwebimage': 'https://github.com/sdwebimage/sdwebimage',
    'swiftygif': 'https://github.com/kirualex/swiftygif',
    'tocropviewcontroller': 'https://github.com/timoliver/tocropviewcontroller',
}
# The actual source manifests declare these branch/range constraints.
BRANCHES = {'dkimagepickercontroller':'4.3.9','dkcamera':'master','dkphotogallery':'master'}
VERSION_MIN = {'sdwebimage':(5,10,0),'swiftygif':(5,3,0),'tocropviewcontroller':(2,6,0)}
FILE_PICKER_SHA = 'd6405a5d4fa7a7de96d8c5bfefecb30362811789dea9a6f1e514b8a1be8d52ed'
LOCK_PATHS = (
    'ios/Runner.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved',
    'ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved',
)
FIRST_TIMEOUT = 480
RETRY_TIMEOUT = 300
CAPTURE_RESERVE = 600
GLOBAL_CAPTURE_BUDGET = 130 * 60  # hard 160-minute workflow leaves setup/upload/cleanup time
PHASE_BUDGETS = {'weekday': 70 * 60, 'saturday': 40 * 60, 'sunday': 40 * 60}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def strict_json(raw):
    def pairs(items):
        result = {}
        for k, v in items:
            require(k not in result, 'Duplicate SwiftPM lock field')
            result[k] = v
        return result
    def invalid(_value):
        raise ValueError('Non-finite SwiftPM lock number')
    return json.loads(raw, object_pairs_hook=pairs, parse_constant=invalid)


def canonical_remote(value):
    require(isinstance(value, str), 'Invalid SwiftPM origin')
    url = urlsplit(value)
    require(url.scheme == 'https' and url.netloc.lower() == 'github.com'
            and not url.query and not url.fragment and url.username is None and url.password is None,
            'Unreviewed SwiftPM remote')
    path = url.path.rstrip('/').removesuffix('.git').lower()
    require(re.fullmatch(r'/[a-z0-9._-]+/[a-z0-9._-]+', path) is not None, 'Invalid SwiftPM repository path')
    return 'https://github.com' + path


def parse_lock(raw):
    require(isinstance(raw, bytes) and 0 < len(raw) <= 64 * 1024, 'Invalid SwiftPM lock size')
    parsed = strict_json(raw)
    require(isinstance(parsed, dict) and type(parsed.get('version')) is int
            and parsed['version'] in (2, 3) and isinstance(parsed.get('pins'), list),
            'Unsupported generated SwiftPM lock format')
    pins = {}
    for entry in parsed['pins']:
        require(isinstance(entry, dict) and entry.get('kind') == 'remoteSourceControl', 'Unreviewed SwiftPM pin kind')
        name = entry.get('identity')
        require(name in REMOTES and name not in pins, 'Unexpected or duplicate SwiftPM dependency')
        location = canonical_remote(entry.get('location'))
        require(location == REMOTES[name], 'SwiftPM reference origin changed')
        state = entry.get('state')
        require(isinstance(state, dict) and set(state) <= {'revision','version','branch'},
                'Unknown SwiftPM pin state')
        revision = state.get('revision')
        require(isinstance(revision, str) and re.fullmatch(r'[0-9a-f]{40}', revision) is not None,
                'SwiftPM lock lacks an exact Git commit')
        refs = {k:state[k] for k in ('version','branch') if state.get(k) is not None}
        require(len(refs) == 1 and all(isinstance(v,str) and 0 < len(v) <= 128 for v in refs.values()),
                'SwiftPM pin lacks one reviewed version/branch')
        if name in BRANCHES:
            require(refs == {'branch':BRANCHES[name]}, 'Reviewed SwiftPM branch changed')
        else:
            minimum = VERSION_MIN[name]
            version = refs.get('version','')
            require(re.fullmatch(r'\d+\.\d+\.\d+',version) is not None,
                    'SwiftPM version must be an exact stable release')
            actual = tuple(map(int,version.split('.')))
            require(actual >= minimum and actual[0] == minimum[0], 'SwiftPM version is outside reviewed source range')
        pins[name] = dict(origin=location, revision=revision, **refs)
    require(set(pins) == set(REMOTES), 'Incomplete actual SwiftPM lock')
    return pins


def lock_files(app):
    paths = []
    raws = []
    app = app.resolve()
    for rel in LOCK_PATHS:
        path = app / rel
        if not path.exists() and not path.is_symlink():
            continue
        require(path.is_file() and not path.is_symlink()
                and path.resolve().is_relative_to(app / 'ios'), 'Unsafe generated Package.resolved')
        raw = path.read_bytes()
        parse_lock(raw)
        paths.append(rel)
        raws.append(raw)
    require(not raws or all(raw == raws[0] for raw in raws), 'Conflicting generated Package.resolved files')
    return (raws[0] if raws else None), paths


def plugin_manifest(app):
    data = strict_json((app/'.flutter-plugins-dependencies').read_bytes())
    entries = [e for e in data['plugins']['ios'] if e.get('name') == 'file_picker']
    require(len(entries) == 1 and isinstance(entries[0].get('path'), str), 'Missing exact iOS file_picker plugin')
    manifest = Path(entries[0]['path'])/'ios/file_picker/Package.swift'
    require(manifest.is_file() and sha(manifest.read_bytes()) == FILE_PICKER_SHA,
            'Actual file_picker Swift package manifest differs from pinned pub archive')
    return FILE_PICKER_SHA


def git(path,*args):
    return subprocess.check_output(['git','-C',str(path),*args],text=True,timeout=30).strip()


def checkout_origin(checkout, packages):
    remote = git(checkout,'remote','get-url','origin')
    url = urlsplit(remote)
    if url.scheme == 'https':
        return canonical_remote(remote)
    # SwiftPM can clone the actual checkout from its local bare repository.
    # Only follow that one local mirror inside the exact SourcePackages dir.
    require(url.scheme in ('','file') and not url.netloc and not url.query and not url.fragment,
            'Unexpected SwiftPM local mirror origin')
    local = Path(unquote(url.path))
    mirror = (checkout/local).resolve() if not local.is_absolute() else local.resolve()
    mirrors = packages/'repositories'
    require(mirror.is_dir() and mirror.is_relative_to(mirrors.resolve())
            and git(mirror,'rev-parse','--is-bare-repository') == 'true',
            'SwiftPM origin is not an approved local bare mirror')
    return canonical_remote(git(mirror,'remote','get-url','origin'))


def verify_checkouts(app, pins):
    packages = (app/'build/ios/SourcePackages').resolve()
    checkouts = packages/'checkouts'
    require(packages.is_relative_to(app.resolve()) and checkouts.is_dir() and not checkouts.is_symlink(),
            'Missing real SwiftPM source checkouts')
    actual = {}
    for path in checkouts.iterdir():
        name = path.name.lower().removesuffix('.git')
        require(name in pins and name not in actual and path.is_dir() and not path.is_symlink()
                and path.resolve().is_relative_to(checkouts), 'Unexpected SwiftPM checkout')
        revision = git(path,'rev-parse','--verify','HEAD^{commit}')
        origin = checkout_origin(path, packages)
        require(revision == pins[name]['revision'] and origin == pins[name]['origin']
                and not git(path,'status','--porcelain','--untracked-files=no'),
                'Actual SwiftPM checkout origin, Git revision or clean tree differs from lock')
        actual[name] = dict(revision=revision,origin=origin)
    require(set(actual) == set(pins), 'Missing actual SwiftPM checkout')
    return actual


def validate_receipt(receipt):
    require(isinstance(receipt,dict) and set(receipt) ==
            {'lockText','lockSha256','lockPaths','pins','checkouts','filePickerManifestSha256'},
            'Missing SwiftPM provenance proof')
    require(isinstance(receipt['lockText'],str), 'Missing exact Package.resolved bytes')
    raw = receipt['lockText'].encode('utf-8')
    pins = parse_lock(raw)
    paths = receipt['lockPaths']
    require(receipt['lockSha256'] == sha(raw) and receipt['pins'] == pins
            and receipt['filePickerManifestSha256'] == FILE_PICKER_SHA
            and isinstance(paths,list) and paths == [p for p in LOCK_PATHS if p in paths] and bool(paths)
            and receipt['checkouts'] == {n:dict(revision=p['revision'],origin=p['origin']) for n,p in pins.items()},
            'Wrong actual SwiftPM lock, paths or checkout proof')
    return raw


class PinState:
    def __init__(self):
        self.raw = None
        self.retry_used = False

    def observe(self, app, *, complete=False):
        raw, paths = lock_files(app)
        if self.raw is not None:
            require(raw == self.raw, 'Package.resolved removed or changed during recovery')
        elif raw is not None:
            self.raw = raw
        if not complete:
            return None
        require(raw is not None, 'Successful SwiftPM resolution did not produce Package.resolved')
        pins = parse_lock(raw)
        proof = dict(lockText=raw.decode('utf-8'),lockSha256=sha(raw),lockPaths=paths,pins=pins,
                     checkouts=verify_checkouts(app,pins),filePickerManifestSha256=plugin_manifest(app))
        validate_receipt(proof)
        return proof


def bounded_resolve(supervisor, command, cwd, log, remaining, pristine, state, app):
    require(pristine() and command[-1:] == ['-resolvePackageDependencies'],
            'SwiftPM retry only before real app/callback activity')
    state.observe(app)
    first = min(FIRST_TIMEOUT, remaining()-CAPTURE_RESERVE)
    require(first >= 60, 'Insufficient phase budget for bounded SwiftPM resolve')
    try:
        supervisor.run_native_command(command,cwd,log,first)
    except subprocess.TimeoutExpired as exc:
        # Original run_native_command kills its process group before raising.
        # Retry exactly the observed resolve command only, with the same cache.
        if (state.retry_used or not pristine() or exc.cmd != command or first < FIRST_TIMEOUT
                or remaining()-CAPTURE_RESERVE < RETRY_TIMEOUT):
            raise
        state.retry_used = True
        state.observe(app)  # preserve any already materialized valid lock
        print('Exact pre-build SwiftPM resolve timeout; one bounded retry with unchanged references/cache.',flush=True)
        supervisor.run_native_command(command,cwd,log.with_name(log.stem+'-retry.log'),RETRY_TIMEOUT)
    require(pristine(), 'App activity occurred during SwiftPM resolution')
    state.observe(app,complete=True)


@contextmanager
def install_guard(record, supervisor, state, phase, global_deadline, *, clock=time.monotonic):
    """Reuse the original Xcode command construction and app/assertion supervisor."""
    require(phase in PHASE_BUDGETS, 'Unknown native phase budget')
    phase_deadline = min(global_deadline,clock()+PHASE_BUDGETS[phase])
    original_guard = record.guarded_capture

    def guard(command,app,log,device,*,pristine,total_timeout=3600,**kwargs):
        require(pristine() and supervisor.reviewed_sdk(app) and supervisor.project_ready(app)
                and platform.system() == 'Darwin', 'Missing exact generated iOS recovery project or fresh capture')
        state.observe(app)
        plugin_manifest(app)
        timeout = min(total_timeout,phase_deadline-clock())
        require(timeout >= CAPTURE_RESERVE+60, 'Native phase/global budget exhausted')
        original_warm = supervisor.prewarm

        def warm(app,device,log,remaining):
            require(pristine(), 'No pre-build SPM recovery after capture activity')
            ((resolve,resolve_cwd),(settings,settings_cwd)) = supervisor.xcode_commands(app,device,platform.machine(),os.environ)
            bounded_resolve(supervisor,resolve,resolve_cwd,log.with_name(log.stem+'-resolve.log'),
                            remaining,pristine,state,app)
            settings_timeout = min(supervisor.NATIVE_STEP_TIMEOUT,remaining()-CAPTURE_RESERVE)
            require(settings_timeout >= 30, 'Insufficient native phase budget for Xcode settings')
            output = supervisor.run_native_command(settings,settings_cwd,log.with_name(log.stem+'-settings.log'),settings_timeout)
            supervisor.verified_settings(output)
            state.observe(app,complete=True)
            require(pristine(), 'App activity occurred during pre-build settings')
            print('Validated exact SwiftPM lock/checkouts and original Runner Debug simulator settings.',flush=True)

        try:
            supervisor.prewarm = warm
            original_guard(command,app,log,device,pristine=pristine,total_timeout=timeout,**kwargs)
        finally:
            supervisor.prewarm = original_warm
        # The unchanged real Flutter build must not rewrite binary dependency
        # references or the lock established by prewarm.
        state.observe(app,complete=True)
        require(clock() < phase_deadline, 'Native phase exceeded its wall-clock budget')

    try:
        record.guarded_capture = guard
        yield
    finally:
        record.guarded_capture = original_guard
