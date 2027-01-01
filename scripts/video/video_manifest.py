"""Fail-closed checksum, identity and scene/timecode coverage verifier for downloaded video artifacts."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import math
from pathlib import Path
import re
import stat
import subprocess
from video_profiles import profile as select_profile, require_compatible
import portrait_video


def require(ok, message):
    if not ok:
        raise ValueError(message)


def sha(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f,'sha256').hexdigest()


def validate_identity(identity, key):
    body=dict(identity); ident=body.pop('key')
    require(ident==key==hashlib.sha256(json.dumps(body,sort_keys=True).encode()).hexdigest(), 'Wrong immutable capture key')
    platform=body['platform']; channel=body['channel']; tag=body['tag']
    select_profile(platform,body['profile'])
    require_compatible(body['sha'],platform,body['profile'])
    tags={'stable':r'v\d+\.\d+\.\d+(?:\.a\d+)?', 'beta':r'v\d+\.\d+\.\d+-beta\.\d+'}
    require(body['schema']=='journal-native-video-v1' and re.fullmatch(r'[0-9a-f]{40}',body['sha']) and
            re.fullmatch(r'[0-9a-f]{40}',body['recipe']) and platform in ('ios','android') and
            body['theme'] in ('light','dark') and channel in tags and re.fullmatch(tags[channel],tag) and
            isinstance(body['release_id'],int) and body['release_id']>0 and
            body['runner'] in (('macos-15','macos-26-intel') if platform=='ios' else
                               (portrait_video.RUNNER,) if portrait_video.eligible(identity) else ('ubuntu-latest',)),
            'Malformed release identity')
    portrait_video.hardened(identity)
    assets=body['assets']
    expected={f'Journal-{tag}-{p}.{ext}' for p,ext in [('android','apk'),('ios','ipa')]}
    require(set(assets)==expected and all(re.fullmatch(r'sha256:[a-f0-9]{64}',s) for s in assets.values()),
            'Unverifiable released APK/IPA identity')


def verify(root, key, run=None, attempt=None, app=None):
    require(root.is_dir() and not root.is_symlink() and re.fullmatch(r'[0-9a-f]{64}',key), 'Invalid artifact root or key')
    paths={p.name:p for p in root.iterdir()}
    require(all(stat.S_ISREG(p.lstat().st_mode) and not p.is_symlink() for p in paths.values()), 'Unexpected artifact entry')
    require({'manifest.json','installed.json'} <= paths.keys(),'Missing completion receipts')
    proof=json.loads(paths['manifest.json'].read_text()); identity=proof['identity']
    validate_identity(identity,key)
    hardened=portrait_video.hardened(identity)
    start=datetime.fromisoformat(proof['startedUtc']); finish=datetime.fromisoformat(proof['finishedUtc'])
    require(start.tzinfo is not None and finish.tzinfo is not None and start.utcoffset()==finish.utcoffset()==timezone.utc.utcoffset(None) and start<finish, 'Invalid UTC capture interval')
    if run is not None:
        require(str(proof['run'])==run, 'Mismatched recording run')
    if attempt is not None:
        require(str(proof['attempt'])==attempt, 'Mismatched recording attempt')
    require(sha(paths['installed.json'])==proof['installedSHA256'] and
            all(re.fullmatch(r'[0-9a-f]{64}',proof[k]) for k in ('fixtureSHA256','baseFixtureSHA256','lockSHA256','sourceLockSHA256')), 'Invalid install/fixture proof')
    expected=proof['expectedScenes']; theme=identity['theme']
    require(len(expected)==len(set(expected))==proof['sceneCount']>0 and
            all(re.fullmatch(theme+r'/[A-Za-z0-9-]+',v) for v in expected),'Invalid scene registry')
    seen=[]; names=set(); prev_end=0
    spec=select_profile(identity['platform'],identity['profile']);size=spec['encodedFramebuffer']
    device=proof['device']; require(device['profile']==identity['profile'] and device['model']==spec['model'] and
            device['orientation']==spec['orientation'] and tuple(device['nativeFramebuffer'])==spec['nativeFramebuffer'] and
            tuple(device['videoFramebuffer'])==size,'Wrong native device/display identity')
    wide=spec['orientation']=='landscape'; ios_wide=wide and identity['platform']=='ios'
    if identity['platform']=='ios':
        require(device['environment']=='iOS Simulator' and device['os']=='26.2','Wrong Simulator runtime')
    else:
        require(device['environment']=='Android Emulator' and device['api']=='36' and device['fingerprint'] and
                re.fullmatch(r'[0-9a-f]{64}',device['configSHA256']),'Wrong native AVD receipt')
        metrics=device['flutterView']
        require(metrics['widthPixels']==spec['nativeFramebuffer'][0] and
                (metrics['heightPixels']==spec['nativeFramebuffer'][1] if wide else 0<metrics['heightPixels']<=spec['nativeFramebuffer'][1]) and
                metrics['devicePixelRatio']==(2.0 if wide else 2.5),'Wrong actual Flutter viewport')
    receipt=json.loads(paths['installed.json'].read_text())
    if identity['platform']=='ios':
        require(receipt['tag']==identity['tag'] and receipt['sourceSHA']==identity['sha'] and
                receipt['recipeSHA']==identity['recipe'] and receipt['model']==spec['model'] and
                receipt['bundleID']=='eugggeneee.journal' and receipt['fixtureSHA256']==proof['baseFixtureSHA256'] and
                receipt['sourceLockSHA256']==proof['sourceLockSHA256'] and
                receipt['runtime'].endswith('.iOS-26-2') and len(receipt['installedSHA256'])>=3 and
                all(re.fullmatch(r'[0-9a-f]{64}',v) for v in receipt['installedSHA256'].values()),
                'Installed simulator source/fixture/runtime proof mismatch')
    else:
        require(re.fullmatch(r'[0-9a-f]{64}',receipt['installedSHA256']),'Invalid installed debug APK digest')
        if hardened:
            from android_anr import FILES, evidence
            from portrait_ready import RECEIPT, validate as validate_readiness
            require(RECEIPT in paths and sha(paths[RECEIPT])==device['portraitReadinessSHA256'],'Portrait readiness evidence mismatch')
            validate_readiness(json.loads(paths[RECEIPT].read_text()))
            require(len(expected)==portrait_video.SCENES and receipt['builtSHA256']==receipt['installedSHA256'] and
                    receipt['sourceSHA']==identity['sha'] and receipt['recipeSHA']==identity['recipe'] and
                    receipt['fixtureSHA256']==proof['fixtureSHA256'] and receipt['gradleStoppedBeforeCapture'] is True and
                    receipt['serial']==device['serial'] and device['guestCores']==3 and
                    'Journal absent' in device['preinstallAdmission'] and 'observed for' in device['preinstallAdmission'],
                    'Wrong exact portrait host or test APK proof')
            require(set(FILES)<=paths.keys() and evidence(root,device['serial'])==proof['androidAnrProof'],
                    'Native ANR evidence mismatch')
    rotation=0; raw_size=size
    if wide:
        from wide_fixture import CORE,PAGES,FORMS,OPTIONAL_PAGES
        mandatory={theme+'/'+s for s in (*CORE,*(x[0] for x in PAGES),*(x[0] for x in FORMS))}
        require(mandatory<=set(expected)<=mandatory|{theme+'/'+x[0] for x in OPTIONAL_PAGES},'Incorrect landscape route coverage')
    if app is not None:
        require(subprocess.check_output(['git','-C',str(app),'rev-parse','HEAD'],text=True).strip()==identity['sha'],
                'Coverage verifier checked out a different release')
        source_lock=subprocess.check_output(['git','-C',str(app),'show','HEAD:pubspec.lock'])
        require(hashlib.sha256(source_lock).hexdigest()==proof['sourceLockSHA256'],'Wrong exact release lock digest')
        if wide:
            from wide_fixture import ids
            expected_source=ids(app)
        else:
            from native import scenes
            expected_source=scenes(app)
        require(set(expected)=={theme+'/'+scene for scene in expected_source},'Missing or substituted exact release scene')
    if ios_wide:
        orientation=device['videoOrientation']; rotation=orientation['rotationDegrees']; raw_size=tuple(orientation['rawSize'])
        require(rotation in (-90,0,90) and (raw_size[::-1] if rotation else raw_size)==size and
                all(re.fullmatch(r'[0-9a-f]{64}',orientation[k]) for k in ('calibrationVideoSHA256','calibrationFrameSHA256')),
                'Wrong calibrated native video geometry')

    for i,chapter in enumerate(proof['chapters'],1):
        name=f'chapter-{i:03d}.mp4'
        require(chapter['file']==name and name in paths and name not in names,'Missing or duplicate chapter')
        p=paths[name]; names.add(name)
        require(p.stat().st_size==chapter['bytes'] and sha(p)==chapter['sha256'] and chapter['bytes']>0,'Video checksum/length mismatch')
        started,ended,duration=map(float,(chapter['started'],chapter['ended'],chapter['durationSeconds']))
        require(all(math.isfinite(x) for x in (started,ended,duration)) and prev_end<=started<ended and
                0<duration and abs(duration-(ended-started))<=3 and (chapter['width'],chapter['height'])==size and
                isinstance(chapter['frames'],int) and chapter['frames']>=2 and
                abs(chapter['measuredFps']-chapter['frames']/duration)<.001 and
                0<chapter['maxInterframeSeconds']<=2,'Invalid video timing/geometry')
        require((chapter['encodedWidth'],chapter['encodedHeight'])==raw_size and chapter['rotationDegrees']==rotation,
                'Native capture geometry differs from calibrated profile')
        if hardened:
            # Independently re-probe the actual original MP4, not producer claims.
            from native import probe
            observed=probe(p,size,rotation,platform='android')
            require(all(chapter[k]==v for k,v in observed.items()),'Readback raw video proof differs')
        if ios_wide:
            require(re.fullmatch(r'[0-9a-f]{64}',chapter['nativeSHA256']) and
                    re.fullmatch(r'[0-9a-f]{64}',chapter['nativePacketSHA256']) and
                    isinstance(chapter['containerOrientationChanged'],bool) and
                    (chapter['containerOrientationChanged'] or chapter['nativeSHA256']==chapter['sha256']),
                    'Missing lossless native orientation receipt')
        prev_end=ended; last=-1
        require(chapter['scenes'],'Empty chapter')
        for entry in chapter['scenes']:
            offset=entry['wallOffsetSeconds']
            require(math.isfinite(offset) and last<=offset<=duration+1.5,'Invalid coverage timestamp')
            last=offset; seen.append(entry['id'])
    require(len(seen)==len(set(seen)) and set(seen)==set(expected),'Missing/duplicate/unexpected scene coverage')
    require(set(paths)==names|{'manifest.json','installed.json'}|(set(FILES)|{RECEIPT} if hardened else set()),'Unexpected artifact file')
    print(f'Verified {len(names)} chapter(s), {len(seen)} scene(s), key {key}')
    return proof

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('root',type=Path);p.add_argument('--key',required=True);p.add_argument('--run');p.add_argument('--attempt');p.add_argument('--app',type=Path)
    a=p.parse_args();verify(a.root,a.key,a.run,a.attempt,a.app)
