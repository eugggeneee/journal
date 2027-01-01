"""Motion-only admission: exact official Google APIs API 36.1 rev4.

Both sides use the same stock Google APIs userdebug image. Other native
recipes retain their own targets. This is hosted emulator evidence.
"""
import hashlib
import json
import os
from pathlib import Path
import re
import xml.etree.ElementTree as ET

AVD = 'Journal_Pixel10_AppScreens'
PACKAGE = 'system-images;android-36.1;google_apis;x86_64'
IMAGE_DIR = Path('system-images/android-36.1/google_apis/x86_64')
RECEIPT = 'journal-android-motion-image.json'
# Actual official x86_64-36.1_r04.zip (1960532087 bytes, Google SHA1
# 15261872d5f0ae4b5728faefd0380d51b61a5b23, downloaded SHA256
# d4e62da6f1ef0bf217657e51f42e48638a15355e6f4112762a6ceabfba6cef21).
# Pin original small metadata files and the live system partition identity;
# do not rehash several GiB immediately before the cold AVD starts.
SOURCE_SHA = 'f47c94dabcd8e4d86875a3250b91001a1828f3e2252bcdc5baa43121059daad1'
BUILD_SHA = 'bfc8fee20f079f7f2909ce46e1880a91ed518dcc3b8872c7604eef7de800dc57'
FINGERPRINT = 'google/sdk_gphone64_x86_64/emu64xa:16/BE4B.251210.005/14574095:userdebug/dev-keys'
IMAGE = dict(package=PACKAGE, target='google_apis', label='Google APIs',
             revision=4, apiLevel='36.1', extensionLevel=20, baseSdk=True,
             abi='x86_64', vendor='google', sourcePropertiesSHA256=SOURCE_SHA,
             buildPropertiesSHA256=BUILD_SHA)
PROFILE = dict(name='Pixel 10', manufacturer='Google', imageDirectory=IMAGE_DIR.as_posix(),
               tag='google_apis', playStoreEnabled=False, abi='x86_64',
               cores=3, ramMiB=4096)
GUEST = dict(systemFingerprint=FINGERPRINT, sdk='36', sdkFull='36.1', abi='x86_64')
GMS = 'package:com.google.android.gms'
HEX = r'[0-9a-f]{64}'


def require(ok, message):
    if not ok:
        raise ValueError(message)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def context():
    ctx = {key: os.environ.get(env, '') for key, env in
           [('source', 'SOURCE_SHA'), ('recipe', 'RECIPE_SHA'), ('side', 'SIDE'),
            ('run', 'GITHUB_RUN_ID'), ('attempt', 'GITHUB_RUN_ATTEMPT')]}
    require(os.getenv('GITHUB_ACTIONS') == 'true' and
            os.getenv('RUNNER_ENVIRONMENT') == 'github-hosted' and
            os.getenv('GITHUB_REPOSITORY') == 'eugggeneee/journal' and
            os.getenv('GITHUB_JOB') == 'compare' and os.getenv('PLATFORM') == 'android',
            'Expected owner hosted Android motion comparison')
    require(all(re.fullmatch(r'[0-9a-f]{40}', ctx[k]) for k in ('source', 'recipe')) and
            all(re.fullmatch(r'[1-9][0-9]*', ctx[k]) for k in ('run', 'attempt')) and
            ctx['side'] in ('baseline', 'candidate') and
            (ctx['source'] == ctx['recipe']) == (ctx['side'] == 'candidate'),
            'Wrong motion image role')
    return ctx


def directory(env):
    path = Path(os.environ.get(env, ''))
    require(path.is_absolute() and path.is_dir(), 'Missing SDK/AVD runner directory: ' + env)
    return path


def owned_file(path):
    require(path.is_file() and not path.is_symlink(), 'Missing/nonregular motion image evidence: ' + str(path))
    return path


def sdk_identity():
    root = directory('ANDROID_HOME') / IMAGE_DIR
    source = owned_file(root/'source.properties')
    build = owned_file(root/'build.prop')
    # source.properties from the official archive identifies revision 4,
    # API 36.1, extension 20/base SDK, x86_64 ABI, Google APIs tag/vendor.
    source_sha, build_sha = digest(source), digest(build)
    require(source_sha == SOURCE_SHA and build_sha == BUILD_SHA,
            'Unexpected Google APIs API 36.1 rev4 metadata: sourceSHA256=' +
            source_sha + ' buildSHA256=' + build_sha)
    # Also require the SDK manager's own installed package path/revision.
    # Its schema serialization may vary; the exact original properties above
    # bind the detailed metadata without assuming one JAXB namespace version.
    metadata = owned_file(root/'package.xml')
    xml = ET.parse(metadata).getroot()
    for node in xml.iter():
        node.tag = node.tag.rsplit('}', 1)[-1]
    packages = xml.findall('localPackage')
    require(len(packages) == 1 and packages[0].get('path') == PACKAGE,
            'Unexpected installed SDK image path')
    revisions = packages[0].findall('revision')
    require(len(revisions) == 1, 'Missing or ambiguous SDK revision')
    revision = revisions[0]
    require([x.text for x in revision.findall('major')] == ['4'] and
            all(child.tag in ('major', 'minor', 'micro') for child in revision) and
            all(len(revision.findall(k)) <= 1 and revision.findtext(k, '0') == '0'
                for k in ('minor', 'micro')), 'Unexpected installed SDK image revision')
    return dict(IMAGE, packageMetadataSHA256=digest(metadata))


def config_path():
    # Pinned action src/emulator-manager.ts creates this AVD, then appends
    # the explicit CPU/RAM configuration, before executing its preboot hook.
    return owned_file(directory('ANDROID_AVD_HOME')/(AVD+'.avd')/'config.ini')


def profile_identity(path):
    values = {}
    for line in path.read_text().splitlines():
        if '=' in line:
            key, value = (item.strip() for item in line.split('=', 1))
            values.setdefault(key, []).append(value)

    def value(key, *, appended=False):
        rows = values.get(key, [])
        require(rows and (appended or len(rows) == 1), 'Missing/ambiguous AVD setting: ' + key)
        return rows[-1]

    image = Path(value('image.sysdir.1'))
    sdk = directory('ANDROID_HOME')
    actual = dict(tag=value('tag.id'), playStore=value('PlayStore.enabled'),
                  abi=value('abi.type'), name=value('hw.device.name'),
                  manufacturer=value('hw.device.manufacturer'),
                  cores=value('hw.cpu.ncore', appended=True),
                  ram=value('hw.ramSize', appended=True),
                  imageMatches=(sdk/image).resolve() == (sdk/IMAGE_DIR).resolve())
    require(actual['imageMatches'] and actual['tag'] == 'google_apis' and
            actual['playStore'] == 'false' and actual['abi'] == 'x86_64' and
            actual['name'].lower() in ('pixel_10', 'pixel 10') and
            actual['manufacturer'].lower() == 'google' and actual['cores'] == '3' and
            actual['ram'] in ('4096M', '4096'),
            'Unexpected exact Google APIs Pixel 10 AVD profile: ' + json.dumps(actual,sort_keys=True))
    return dict(PROFILE)


def snapshot(path):
    return dict(image=sdk_identity(), profile=profile_identity(path), configSHA256=digest(path))


def write_new(path, value):
    with path.open('xb') as stream:
        stream.write((json.dumps(value, sort_keys=True, indent=2) + '\n').encode())


def preboot():
    ctx = context()
    path = directory('RUNNER_TEMP')/RECEIPT
    require(not path.exists() and not path.is_symlink(), 'Existing motion image preboot receipt')
    result = dict(schema=1, context=ctx, **snapshot(config_path()))
    write_new(path, result)
    print('Exact Android motion preboot image:', json.dumps(result, sort_keys=True), flush=True)


def valid_hash(value):
    return isinstance(value, str) and re.fullmatch(HEX, value)


def same_json(actual, expected):
    # Ordinary Python equality conflates bool/int and int/float. A retained
    # provenance receipt must have the same values *and* JSON value types.
    return json.dumps(actual,sort_keys=True) == json.dumps(expected,sort_keys=True)


def validate_preboot(raw):
    require(set(raw) == {'schema', 'context', 'image', 'profile', 'configSHA256'} and
            type(raw['schema']) is int and raw['schema'] == 1 and
            same_json(raw['context'],context()) and same_json(raw['profile'],PROFILE) and
            valid_hash(raw['image'].get('packageMetadataSHA256')) and
            same_json(raw['image'],dict(IMAGE, packageMetadataSHA256=raw['image']['packageMetadataSHA256'])) and
            valid_hash(raw['configSHA256']), 'Wrong motion image preboot receipt')
    return raw


def enabled_play_services(rows):
    return (isinstance(rows, list) and
            all(isinstance(row, str) and re.fullmatch(r'package:[A-Za-z0-9_.]+', row) and
                GMS.removeprefix('package:') in row for row in rows) and
            rows.count(GMS) == 1 and len(rows) == len(set(rows)))


def admit(out, config, adb, read, fingerprint):
    # Read-only live queries on the already verified disposable device,
    # after the original launcher/ANR gate, before any settings mutation.
    require(len(adb) == 3 and adb[:2] == ['adb', '-s'] and
            re.fullmatch(r'emulator-\d+', adb[2]) and config.samefile(config_path()),
            'Motion image must use exact disposable AVD config/serial')
    raw = validate_preboot(json.loads(owned_file(directory('RUNNER_TEMP')/RECEIPT).read_text()))
    current = snapshot(config)
    require(raw['image'] == current['image'] and raw['profile'] == current['profile'],
            'Motion image/profile changed after preboot')
    live = {key: read(*adb, 'shell', *command, timeout=8) for key, command in
            [('systemFingerprint', ('getprop', 'ro.system.build.fingerprint')),
             ('sdk', ('getprop', 'ro.build.version.sdk')),
             ('sdkFull', ('getprop', 'ro.build.version.sdk_full')),
             ('abi', ('getprop', 'ro.product.cpu.abi'))]}
    # PackageManager's filter is a substring, so allow genuine additional
    # matching rows but require the exact enabled Google Play services package.
    gms = read(*adb, 'shell', 'pm', 'list', 'packages', '-e', 'com.google.android.gms', timeout=8).splitlines()
    require(live == GUEST and enabled_play_services(gms) and fingerprint and '/' in fingerprint,
            'Unexpected live Google APIs API 36.1 guest identity or missing Google Play services: ' +
            json.dumps(dict(live, googlePlayPackages=gms),sort_keys=True))
    receipt = out/'android-motion-image.json'
    write_new(receipt, dict(preboot=raw, configSHA256=current['configSHA256'],
                           guest=dict(live, serial=adb[2], avd=AVD, fingerprint=fingerprint,
                                      googlePlayPackages=gms)))
    return dict(systemImage=IMAGE, nativeImageSHA256=digest(receipt),
                configSHA256=current['configSHA256'])


def verify(out, review, serial):
    device = review['device']
    receipt = owned_file(out/'android-motion-image.json')
    proof = json.loads(receipt.read_text())
    require(device['nativeImageSHA256'] == digest(receipt) and same_json(device['systemImage'],IMAGE) and
            set(proof) == {'preboot', 'configSHA256', 'guest'} and
            proof['configSHA256'] == device['configSHA256'] and valid_hash(proof['configSHA256']) and
            re.fullmatch(r'emulator-\d+', serial) and
            device['fingerprint'] and '/' in device['fingerprint'] and
            enabled_play_services(proof['guest'].get('googlePlayPackages')) and
            proof['guest'] == dict(GUEST, serial=serial, avd=AVD, fingerprint=device['fingerprint'],
                                   googlePlayPackages=proof['guest']['googlePlayPackages']),
            'Android native motion image receipt mismatch')
    validate_preboot(proof['preboot'])


if __name__ == '__main__':
    preboot()
