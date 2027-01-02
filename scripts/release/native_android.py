"""Disposable native-gate APK identity and test-only capability instrumentation."""
import hashlib
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import subprocess
import tempfile


BUILD_TOOLS = '37.0.0'


def sdk_root():
    declared = [Path(os.environ[key]) for key in ('ANDROID_SDK_ROOT','ANDROID_HOME') if os.environ.get(key)]
    if not declared or any(not p.is_absolute() for p in declared):
        raise RuntimeError('Missing absolute Android SDK root')
    roots = {p.resolve() for p in declared}
    if len(roots) != 1 or not next(iter(roots)).is_dir():
        raise RuntimeError('Missing or conflicting Android SDK roots')
    return next(iter(roots))


def executable(path):
    return path.is_file() and os.access(path, os.X_OK)


def sdk_tool(name, root=None):
    path = (root if root is not None else sdk_root()) / 'build-tools' / BUILD_TOOLS / name
    if not executable(path):
        raise RuntimeError(f'Missing executable pinned Android build tool: {name}')
    return path


def sdkmanager(root):
    # The hosted emulator action adds this to PATH later in the job. At the
    # pre-build step the SDK is installed, but sdkmanager need not be on PATH.
    tools = root / 'cmdline-tools'
    latest = tools / 'latest/bin/sdkmanager'
    if executable(latest):
        return latest
    installed = [p for p in tools.glob('*/bin/sdkmanager')
                 if re.fullmatch(r'[0-9]+(?:\.[0-9]+){0,2}', p.parent.parent.name) and executable(p)]
    if len(installed) != 1:
        raise RuntimeError('Missing or ambiguous installed Android command-line tools')
    return installed[0]


def verify_build_tools(root):
    directory = root / 'build-tools' / BUILD_TOOLS
    properties = (directory / 'source.properties').read_text()
    if re.findall(r'^Pkg\.Revision\s*=\s*([^\s]+)\s*$', properties, re.M) != [BUILD_TOOLS]:
        raise ValueError('Android build-tools revision does not match the pinned SDK package')
    # Tool versions are their own semantic versions, not the SDK package
    # revision (in 37.0.0 aapt reports v0.2-15087165; apksigner reports 0.9).
    if not re.fullmatch(r'Android Asset Packaging Tool, v[0-9]+(?:\.[0-9]+)+(?:-[0-9]+)?',
                        output(sdk_tool('aapt',root),'version').strip()):
        raise ValueError('Invalid aapt version output')
    if not re.fullmatch(r'[0-9]+(?:\.[0-9]+)+', output(sdk_tool('apksigner',root),'version').strip()):
        raise ValueError('Invalid apksigner version output')


def ensure_build_tools():
    root = sdk_root()
    try:
        verify_build_tools(root)
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError):
        manager = sdkmanager(root)
        subprocess.run([str(manager),'--sdk_root='+str(root),'--install','build-tools;'+BUILD_TOOLS],
                       check=True,timeout=300)
        verify_build_tools(root)
    print('Verified Android build-tools '+BUILD_TOOLS)


def output(*args):
    return subprocess.check_output(list(map(str, args)), text=True, timeout=120)


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def signed_fingerprint(report):
    # 37.0 apksigner includes scheme-specific signer labels. Accept exactly
    # one current signer (no lineage) with a single matching SHA-256 identity.
    if ('Verifies' not in report.splitlines() or
            'Number of signers: 1' not in report.splitlines() or
            'Verified using v2 scheme (APK Signature Scheme v2): true' not in report.splitlines()):
        raise ValueError('Native gate APK signature verification failed')
    certs = re.findall(r'^(?:V[23](?:\.\d+)? Signer:|Signer #1) certificate SHA-256 digest: ([a-f0-9]{64})$', report, re.M)
    if not certs or len(set(certs)) != 1 or re.search(r'lineage|past signer|Signer #(?:[2-9]|\d{2,})', report, re.I):
        raise ValueError('Native gate APK does not have exactly one current certificate')
    return certs[0]


def apk_signer(path):
    return signed_fingerprint(output(sdk_tool('apksigner'), 'verify', '--verbose', '--print-certs', path))


def require_debug_identity(path, root, stage):
    expected_version = re.search(r'^version: ([^+\s]+)\+\d+$', (root/'pubspec.yaml').read_text(), re.M)
    expected_code = '1' if stage == 'baseline' else '2'
    actual = output(sdk_tool('aapt'), 'dump', 'badging', path)
    package = re.search(r"^package: name='([^']+)' versionCode='([^']+)' versionName='([^']+)'", actual, re.M)
    if (expected_version is None or package is None or
            package.groups() != ('eugggeneee.journal', expected_code, expected_version.group(1)) or
            'application-debuggable' not in actual.splitlines()):
        raise ValueError('Unexpected disposable APK identity or non-debug APK')


def receipt_path(nonce, device):
    return Path(os.environ['RUNNER_TEMP']) / f'journal-native-{nonce}-{device}-signers.json'


def read_verified_signers(path, nonce, device, stages):
    data = json.loads(path.read_text())
    cert = data['certificateSha256']
    if (data['nonce'] != nonce or data['device'] != device or
            not re.fullmatch('[a-f0-9]{64}', cert) or set(data['apks']) != {s for s, _ in stages}):
        raise ValueError('Stale or incomplete debug signer receipt')
    for stage, root in stages:
        apk = root/'build/app/outputs/flutter-apk/app-debug.apk'
        require_debug_identity(apk, root, stage)
        if data['apks'][stage] != digest(apk) or apk_signer(apk) != cert:
            raise ValueError('Prepared APK signature or bytes changed before installation')
    return data


def sign_test_apks(nonce, device, stages):
    # Never use the production key, a checked-in private key, or a user's debug
    # key. Both builds receive the same per-job ephemeral test identity.
    tmp_root = Path(os.environ['RUNNER_TEMP'])
    with tempfile.TemporaryDirectory(prefix=f'journal-native-{nonce}-{device}-', dir=tmp_root) as folder:
        key = Path(folder)/'disposable.p12'
        password = secrets.token_urlsafe(24)
        env = dict(os.environ, JOURNAL_NATIVE_EPHEMERAL_PASS=password)
        subprocess.run(['keytool','-genkeypair','-keystore',str(key),'-storetype','PKCS12',
                        '-alias','journal-native-debug','-keyalg','RSA','-keysize','2048','-validity','7',
                        '-dname','CN=Journal Native Debug Gate','-storepass:env','JOURNAL_NATIVE_EPHEMERAL_PASS',
                        '-keypass:env','JOURNAL_NATIVE_EPHEMERAL_PASS','-noprompt'], env=env, check=True, timeout=60)
        cert = hashlib.sha256(subprocess.check_output(['keytool','-exportcert','-keystore',str(key),
                            '-storetype','PKCS12','-alias','journal-native-debug','-storepass:env',
                            'JOURNAL_NATIVE_EPHEMERAL_PASS'],env=env,timeout=60)).hexdigest()
        apks={}
        for stage, root in stages:
            apk=root/'build/app/outputs/flutter-apk/app-debug.apk'
            require_debug_identity(apk, root, stage)
            signed=apk.with_name('native-gate-signed.apk')
            if signed.exists(): raise ValueError('Unexpected prior test-signed APK')
            subprocess.run([str(sdk_tool('apksigner')),'sign','--ks',str(key),'--ks-key-alias','journal-native-debug',
                            '--ks-pass','env:JOURNAL_NATIVE_EPHEMERAL_PASS','--key-pass','env:JOURNAL_NATIVE_EPHEMERAL_PASS',
                            '--v4-signing-enabled','false','--out',str(signed),str(apk)],env=env,check=True,timeout=180)
            require_debug_identity(signed, root, stage)
            if apk_signer(signed) != cert: raise ValueError('Ephemeral signing certificate mismatch')
            signed.replace(apk)
            apks[stage]=digest(apk)
        p=receipt_path(nonce,device)
        with p.open('x') as stream:
            json.dump({'nonce':nonce,'device':device,'certificateSha256':cert,'apks':apks},stream)
    return read_verified_signers(p,nonce,device,stages)


def inject_eligibility_probe(root, recipe):
    # Debug-only generated sources; neither the probe class nor the method
    # handler exists in the production APK or the published source generator.
    main=root/'android/app/src/main'
    activity=next((main/'kotlin').rglob('MainActivity.kt'))
    text=activity.read_text()
    marker='"trackingStatus" -> trackOperation(result) { LessonTracking.status(app) }'
    if text.count(marker)!=1: raise ValueError('Unexpected native tracking bridge')
    activity.write_text(text.replace(marker,marker+'\n                "nativeGateEligibility" -> trackOperation(result) { AndroidTrackingEligibility.inspect(app, call.arguments as? Map<*, *>) }'))
    native=main/'java/eugggeneee/journal/LessonTracking.java'
    text=native.read_text()
    # Expose only the exact existing production functions inside this
    # disposable generated host. No reflection or reimplementation of shape.
    for function in ('Notification notification(', 'boolean permissions(', 'boolean promotable('):
        original='private static '+function
        if text.count(original)!=1: raise ValueError('Unexpected tracking capability function')
        text=text.replace(original,'static '+function)
    native.write_text(text)
    target=main/'java/eugggeneee/journal/AndroidTrackingEligibility.java'
    if target.exists(): raise ValueError('Unexpected probe class already present')
    shutil.copyfile(recipe,target)
