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


def sdk_tool(name):
    root = Path(os.environ.get('ANDROID_SDK_ROOT') or os.environ['ANDROID_HOME'])
    path = root / 'build-tools/37.0.0' / name
    if not path.is_file():
        raise RuntimeError(f'Missing pinned Android build tool: {name}')
    return path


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
