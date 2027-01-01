"""Immutable current-run handoff of a debug launch APK, never a release APK."""
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import struct
import subprocess
import zipfile

from native import digest, dump, read, require

HERE=Path(__file__).resolve().parent
PACKAGE='eugggeneee.journal'
APK='build/app/outputs/flutter-apk/app-debug.apk'
LAUNCH_RECEIPT='journal-launch-apk.json'
HANDOFF='journal-launch-handoff.json'
HEX=r'[0-9a-f]{64}'
# Preinstalled on the actual H5 ubuntu24/20261129.29 image. Same verifier
# on both hosts, not whichever build-tools version happens to be newest.
BUILD_TOOLS='37.0.0'
# Google's official Linux build-tools_r37_linux.zip (metadata SHA1 checked).
APKSIG_SHA256='2defad215d7ff52968a409cde528cdaef7918b115e276b8e3378ca7a178e4180'
# Actual keytool and Android Gradle Plugin 9.3.1 / sdk-common32.3.1
# generate these two exact display orders of the same three singleton RDNs.
DEBUG_DNS=('CN=Android Debug,O=Android,C=US','C=US,O=Android,CN=Android Debug')


def context(app):
    values={key:os.environ[env] for key,env in
            [('source','SOURCE_SHA'),('recipe','RECIPE_SHA'),('side','SIDE'),
             ('run','GITHUB_RUN_ID'),('attempt','GITHUB_RUN_ATTEMPT')]}
    require(os.getenv('GITHUB_ACTIONS')=='true' and os.getenv('RUNNER_ENVIRONMENT')=='github-hosted'
            and os.environ['GITHUB_REPOSITORY']=='eugggeneee/journal'
            and os.environ['PLATFORM']=='android', 'Expected owner hosted Android motion job')
    require(all(re.fullmatch(r'[0-9a-f]{40}',values[k]) for k in ('source','recipe'))
            and all(re.fullmatch(r'[1-9][0-9]*',values[k]) for k in ('run','attempt'))
            and values['side'] in ('baseline','candidate')
            and (values['source']==values['recipe'])==(values['side']=='candidate'), 'Wrong launch role')
    require(read('git','rev-parse','HEAD',cwd=app)==values['source'] and
            read('git','rev-parse','HEAD',cwd=HERE)==values['recipe'] and
            not read('git','diff','--name-only','HEAD','--','lib',cwd=app), 'Wrong launch source checkout')
    return values


def artifact_name(ctx, attempt):
    require(re.fullmatch(r'[1-9][0-9]*',attempt) and int(attempt)<=int(ctx['attempt']), 'Wrong producer attempt')
    return f"motion-launch-apk-{ctx['side']}-{ctx['recipe']}-a{attempt}"


def artifact_identity(meta,ctx,artifact_id,sha,producer_attempt):
    require(isinstance(artifact_id,str) and isinstance(sha,str) and isinstance(producer_attempt,str),
            'Missing immutable producer outputs')
    sha=sha.removeprefix('sha256:')
    require(re.fullmatch(r'[1-9][0-9]*',artifact_id) and re.fullmatch(HEX,sha), 'Missing immutable producer output')
    run=meta.get('workflow_run') or {}
    require(meta.get('id')==int(artifact_id) and meta.get('expired') is False and
            meta.get('name')==artifact_name(ctx,producer_attempt) and
            meta.get('digest')=='sha256:'+sha and
            type(meta.get('size_in_bytes')) is int and meta['size_in_bytes']>0 and
            run.get('id')==int(ctx['run']) and run.get('head_sha')==ctx['recipe'],
            'Wrong current-run immutable launch APK artifact')
    return dict(id=int(artifact_id),name=meta['name'],sha256=sha,bytes=meta['size_in_bytes'],
                run=ctx['run'],recipe=ctx['recipe'],producerAttempt=producer_attempt)


def safe_entries(archive, expected=None):
    names=[]
    for entry in archive.infolist():
        name=entry.filename
        pure=PurePosixPath(name)
        mode=stat.S_IFMT(entry.external_attr>>16)
        require(not pure.is_absolute() and '..' not in pure.parts and '\\' not in name
                and name and name==pure.as_posix()+('/' if entry.is_dir() else '')
                and mode in (0,stat.S_IFREG,stat.S_IFDIR), 'Unsafe APK/artifact ZIP member')
        names.append(name)
    require(len(names)==len(set(names)), 'Duplicate APK/artifact ZIP member')
    if expected is not None:
        require(set(names)==expected and all(not entry.is_dir() for entry in archive.infolist()),
                'Unexpected launch artifact members')
    return names


def apk_abis(apk):
    # The packaged Flutter engine and every packaged native library actually
    # have the advertised ELF machine/class; x86_64 is mandatory for this AVD.
    machines={'armeabi-v7a':(1,40),'arm64-v8a':(2,183),'x86':(1,3),'x86_64':(2,62)}
    with zipfile.ZipFile(apk) as z:
        names=safe_entries(z)
        require('assets/flutter_assets/kernel_blob.bin' in names and
                'lib/x86_64/libflutter.so' in names, 'Missing debug x86_64 Flutter payload')
        abis=set()
        for name in names:
            if not name.startswith('lib/') or not name.endswith('.so'):
                continue
            parts=name.split('/')
            require(len(parts)==3 and parts[1] in machines, 'Unknown APK ELF ABI')
            with z.open(name) as entry:
                header=entry.read(20)
            require(len(header)==20 and header[:4]==b'\x7fELF' and header[5]==1 and
                    (header[4],struct.unpack_from('<H',header,18)[0])==machines[parts[1]],
                    'APK native library ELF ABI mismatch')
            abis.add(parts[1])
    return sorted(abis)


def verified_debug_certificate(output):
    # Build Tools 37 prints V3.0/V2/V1 Signer: (actual SDK output), whereas
    # older tools print Signer #1. Do not conflate certs with public keys,
    # SourceStamp signers, rotation signers, or unknown/duplicate records.
    lines=output.splitlines()
    prefixes=r'(V3\.0 Signer:|V2 Signer:|V1 Signer:|Signer #1)'
    digest_rows=[line for line in lines if 'certificate SHA-256 digest:' in line]
    dn_rows=[line for line in lines if 'certificate DN:' in line]
    cert=re.fullmatch(prefixes+r' certificate SHA-256 digest: ([0-9A-Fa-f]{64})',digest_rows[0]) if len(digest_rows)==1 else None
    dn=re.fullmatch(prefixes+r' certificate DN: (CN=Android Debug, ?O=Android, ?C=US|C=US, ?O=Android, ?CN=Android Debug)',
                    dn_rows[0]) if len(dn_rows)==1 else None

    def flag(label):
        values=[line.removeprefix(label) for line in lines if line.startswith(label)]
        return values[0] if len(values)==1 and values[0] in ('true','false') else None

    v1=flag('Verified using v1 scheme (JAR signing): ')
    v2=flag('Verified using v2 scheme (APK Signature Scheme v2): ')
    v3=flag('Verified using v3 scheme (APK Signature Scheme v3): ')
    v31=flag('Verified using v3.1 scheme (APK Signature Scheme v3.1): ')
    v32=flag('Verified using v3.2 scheme (APK Signature Scheme v3.2): ')
    stamp=flag('Verified for SourceStamp: ')
    count=[line for line in lines if line.startswith('Number of signers:')]
    scheme='V3.0' if v3=='true' else 'V2' if v2=='true' else 'V1' if v1=='true' else None

    # Rejection diagnostics are only counts, proven booleans and safe public
    # certificate fingerprints. Never dump arbitrary tool text, paths or keys.
    fingerprints=[m.group(1).lower() for line in digest_rows
                  if (m:=re.search(r'certificate SHA-256 digest: ([0-9A-Fa-f]{64})$',line))]
    require(lines.count('Verifies')==1 and 'DOES NOT VERIFY' not in lines and
            count==['Number of signers: 1'] and
            all(v in ('true','false') for v in (v1,v2,v3)) and
            v31==v32==stamp=='false' and scheme is not None and
            cert is not None and dn is not None and cert.group(1)==dn.group(1) and
            lines.index(digest_rows[0])==lines.index(dn_rows[0])+1 and
            cert.group(1) in (scheme+' Signer:','Signer #1'),
            'Expected one verified debug APK signer; '
            f'certificateRows={len(digest_rows)}, subjectRows={len(dn_rows)}, '
            f'oneSigner={count==["Number of signers: 1"]}, knownDebugSubject={dn is not None}, '
            f'v3.1={v31}, v3.2={v32}, sourceStamp={stamp}, fingerprints={fingerprints[:8]}')
    return cert.group(2).lower(),scheme,dn.group(2).replace(', ',',')


def signing(apk):
    # Use only actual installed SDK executables. No extra SDK installation,
    # private signing key transfer, or acceptance of unsigned test binaries.
    sdk=Path(os.environ['ANDROID_HOME'])
    require(sdk.is_absolute(), 'Missing absolute Android SDK')
    tools=sdk/'build-tools'/BUILD_TOOLS
    require(all((tools/name).is_file() and os.access(tools/name,os.X_OK)
                for name in ('apksigner','aapt')), 'Missing pinned installed Android verification tools')
    revision=tools/'source.properties'
    jar=tools/'lib/apksigner.jar'
    require(revision.is_file() and
            [line for line in revision.read_text().splitlines() if line.startswith('Pkg.Revision=')]==
            ['Pkg.Revision='+BUILD_TOOLS] and jar.is_file() and digest(jar)==APKSIG_SHA256,
            'Missing or changed pinned official SDK37 apksig verifier')
    output=read(str(tools/'apksigner'),'verify','--verbose','--print-certs',str(apk),timeout=45)
    certificate,scheme,subject=verified_debug_certificate(output)
    # V3.0 proof-of-rotation can expose only the newest cert in CLI text.
    # The public SDK API disambiguates absent lineage from a valid history.
    java=Path(os.environ['JAVA_HOME'])/'bin/java'
    require(java.is_absolute() and java.is_file() and os.access(java,os.X_OK),
            'Missing installed JDK for apksig verification')
    api_proof=read(str(java),'--class-path',str(jar),'--source','17',
                         str(HERE/'AndroidLaunchSigner.java'),str(apk),timeout=60)
    require(api_proof==certificate+'\n'+subject,
            'Independent apksig certificate/subject/lineage proof mismatch')
    badging=read(str(tools/'aapt'),'dump','badging',str(apk),timeout=45)
    require(re.findall(r"(?m)^package: name='([^']+)'",badging)==[PACKAGE], 'Unexpected launch APK package')
    require(badging.splitlines().count('application-debuggable')==1, 'Expected a debuggable launch APK')
    return dict(certificateSHA256=certificate,certificateSubject=subject,signatureScheme=scheme,
                debuggable=True,lineageAbsent=True,package=PACKAGE,buildToolsVersion=tools.name,
                apksigSHA256=APKSIG_SHA256,
                badgingSHA256=hashlib.sha256(badging.encode()).hexdigest())


def toolchain(app):
    value=json.loads(read('flutter','--version','--machine',cwd=app,timeout=60))
    keys=('frameworkVersion','frameworkRevision','engineRevision','dartSdkVersion')
    require(all(isinstance(value.get(k),str) and value[k] for k in keys), 'Missing actual Flutter toolchain')
    version=json.loads((app/'.fvmrc').read_text())['flutter']
    require(value['frameworkVersion']==version, 'Flutter version differs from source pin')
    return {k:value[k] for k in keys}


def manifest(app,apk,ctx,producer_attempt):
    # The source, exact owned recipe and generated observer are independently
    # rebuilt from the checkouts on both hosts, not taken from the artifact.
    from motion_review import ANDROID_BUILD, LAUNCH, TARGET
    observer=digest(app/LAUNCH)
    require(observer==digest(HERE/'motion_review_launch.dart.in'), 'Unexpected exact launch observer')
    source_lock=subprocess.check_output(['git','show','HEAD:pubspec.lock'],cwd=app,timeout=30)
    return dict(role='debug-motion-launch',schema=1,source=ctx['source'],recipe=ctx['recipe'],
                side=ctx['side'],run=ctx['run'],producerAttempt=producer_attempt,
                command=ANDROID_BUILD,observerSHA256=observer,
                testSHA256=digest(app/TARGET),fixtureSHA256=digest(app/'integration_test/fixture.dart'),
                lockSHA256=digest(app/'pubspec.lock'),sourceLockSHA256=hashlib.sha256(source_lock).hexdigest(),
                fvmSHA256=digest(app/'.fvmrc'),
                toolchain=toolchain(app),binarySHA256=digest(apk),bytes=apk.stat().st_size,
                abis=apk_abis(apk),signing=signing(apk))


def launch_receipt(value):
    return {k:value[k] for k in ('command','observerSHA256','binarySHA256','source','recipe')}


def pack(app,out):
    from motion_review import launch_apk
    ctx=context(app)
    apk=launch_apk(app,build=False)
    value=manifest(app,apk,ctx,ctx['attempt'])
    out.mkdir(parents=True,exist_ok=False)
    shutil.copyfile(apk,out/'app-debug.apk')
    require(digest(out/'app-debug.apk')==value['binarySHA256'], 'Launch copy changed')
    dump(out/'receipt.json',value)


def consume(app,artifact_id,sha,producer_attempt):
    ctx=context(app)
    require(isinstance(artifact_id,str) and re.fullmatch(r'[1-9][0-9]*',artifact_id),
            'Missing producer artifact ID')
    endpoint=f"repos/eugggeneee/journal/actions/artifacts/{artifact_id}"
    meta=json.loads(read('gh','api',endpoint,timeout=30))
    identity=artifact_identity(meta,ctx,artifact_id,sha,producer_attempt)
    temp=Path(os.environ['RUNNER_TEMP'])
    directory=temp/'android-motion-launch-consumer'
    directory.mkdir(exist_ok=False)
    archive=directory/'artifact.zip'
    with archive.open('xb') as target:
        subprocess.run(['gh','api',endpoint+'/zip'],stdout=target,check=True,timeout=180)
    require(archive.stat().st_size==identity['bytes'] and digest(archive)==identity['sha256'],
            'Downloaded original launch artifact ZIP digest mismatch')
    with zipfile.ZipFile(archive) as z:
        safe_entries(z,{'app-debug.apk','receipt.json'})
        value=json.loads(z.read('receipt.json'))
        extracted=directory/'app-debug.apk'
        with z.open('app-debug.apk') as source, extracted.open('xb') as target:
            shutil.copyfileobj(source,target)
    require(value==manifest(app,extracted,ctx,producer_attempt), 'Launch producer source/SDK/ELF/signature/bytes mismatch')
    apk=app/APK
    receipt=temp/LAUNCH_RECEIPT
    handoff=temp/HANDOFF
    require(not any(p.exists() or p.is_symlink() for p in (apk,receipt,handoff)), 'Refusing stale launch consumer files')
    apk.parent.mkdir(parents=True,exist_ok=True)
    shutil.copyfile(extracted,apk)
    require(digest(apk)==value['binarySHA256'], 'Launch APK materialization changed')
    dump(receipt,launch_receipt(value))
    dump(handoff,dict(artifact=identity,manifest=value,consumerAttempt=ctx['attempt']))
    print('Verified immutable current-run Android launch artifact:',identity['name'],identity['sha256'])


def retain(app,out):
    ctx=context(app)
    path=Path(os.environ['RUNNER_TEMP'])/HANDOFF
    handoff=json.loads(path.read_bytes())
    value=handoff['manifest']
    require(handoff['consumerAttempt']==ctx['attempt'] and value['run']==ctx['run'] and
            value['source']==ctx['source'] and value['recipe']==ctx['recipe'] and value['side']==ctx['side']
            and value['binarySHA256']==digest(app/APK), 'Missing or changed admitted Android launch handoff')
    shutil.copyfile(path,out/'launch-handoff.json')
    return handoff


def retire(adb,launch,expected_sha,*,read=read,lifecycle=None):
    # The verified disposable AVD is the only target. Both completed cold/
    # resume lifecycles (same install) must precede planned removal, avoiding
    # Flutter's automatic install-failure uninstall/retry with new debug keys.
    require(len(adb)==3 and adb[:2]==['adb','-s'] and re.fullmatch(r'emulator-\d+',adb[2]),
            'Expected disposable launch emulator')
    require(launch['binarySHA256']==expected_sha and re.fullmatch(HEX,expected_sha), 'Wrong measured launch APK')
    if lifecycle is None:
        from motion_review import lifecycle
    for stage in ('measured','recorded'):
        lifecycle(launch[stage],False)
    require(launch['measured']['cold']['pid']!=launch['recorded']['cold']['pid'],
            'Launch lifecycle did not use independent processes')
    path=read(*adb,'shell','pm','path',PACKAGE,timeout=8)
    require(re.fullmatch(r'package:/data/app/[\w./=+~-]+/base\.apk',path), 'Wrong installed launch package')
    rows=read(*adb,'shell','sha256sum',path.removeprefix('package:'),timeout=30).split()
    require(len(rows)==2 and rows[0]==expected_sha and rows[1]==path.removeprefix('package:'),
            'Refusing removal of an unverified APK')
    signature=rows[0]
    stopped=subprocess.run([*adb,'shell','pidof',PACKAGE],capture_output=True,text=True,timeout=8)
    require(stopped.returncode==1 and not stopped.stdout.strip() and not stopped.stderr.strip(),
            'Measured launch process is not confirmed stopped')
    require(read(*adb,'uninstall',PACKAGE,timeout=90)=='Success', 'Planned launch package removal failed')
    packages=read(*adb,'shell','pm','list','packages',PACKAGE,timeout=8)
    require('package:'+PACKAGE not in packages.splitlines(), 'Launch package still installed')
    return dict(serial=adb[2],package=PACKAGE,installedSHA256=signature,
                processStopped=True,uninstallResponse='Success',packageAbsent=True)


def verify(out,r):
    device=r['device']
    handoff_path=out/'launch-handoff.json'
    retired_path=out/'launch-retired.json'
    require(digest(handoff_path)==device['launchHandoffSHA256'] and
            digest(retired_path)==device['launchRetiredSHA256'], 'Android launch handoff receipt changed')
    handoff=json.loads(handoff_path.read_bytes())
    value=handoff['manifest']
    artifact=handoff['artifact']
    ctx=dict(source=r['source'],recipe=r['recipe'],side='candidate' if r['changed'] else 'baseline',
             run=r['run'],attempt=r['attempt'])
    from motion_review import ANDROID_BUILD
    require(value['schema']==1 and value['role']=='debug-motion-launch' and
            type(value['bytes']) is int and value['bytes']>0 and
            value['command']==r['launch']['command']==ANDROID_BUILD and
            'x86_64' in value['abis'] and
            value['signing']['package']==PACKAGE and
            value['signing']['certificateSubject'] in DEBUG_DNS and
            value['signing']['signatureScheme'] in ('V3.0','V2','V1') and
            value['signing']['debuggable'] is True and
            value['signing']['lineageAbsent'] is True and
            value['signing']['buildToolsVersion']==BUILD_TOOLS and
            value['signing']['apksigSHA256']==APKSIG_SHA256 and
            all(re.fullmatch(HEX,v) for v in (value['fvmSHA256'],value['sourceLockSHA256'],
                value['signing']['certificateSHA256'],value['signing']['badgingSHA256'])) and
            type(artifact['id']) is int and artifact['id']>0 and
            type(artifact['bytes']) is int and artifact['bytes']>0 and
            handoff['consumerAttempt']==ctx['attempt'] and
            all(value[k]==ctx[k] for k in ('source','recipe','side','run')) and
            value['binarySHA256']==r['launch']['binarySHA256'] and
            value['observerSHA256']==r['launch']['observerSHA256'] and
            value['testSHA256']==r['testSHA256'] and value['fixtureSHA256']==r['fixtureSHA256'] and
            value['lockSHA256']==r['lockSHA256'] and
            all(r['toolchain'].get(k)==v for k,v in value['toolchain'].items()) and
            artifact['run']==ctx['run'] and artifact['recipe']==ctx['recipe'] and
            artifact['name']==artifact_name(ctx,value['producerAttempt']) and
            artifact['producerAttempt']==value['producerAttempt'] and re.fullmatch(HEX,artifact['sha256']),
            'Launch producer/measurement provenance mismatch')
    require(json.loads(retired_path.read_bytes())==
            dict(serial=r['command'][r['command'].index('-d')+1],package=PACKAGE,
                 installedSHA256=value['binarySHA256'],processStopped=True,
                 uninstallResponse='Success',packageAbsent=True), 'Unverified launch APK removal')


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('mode',choices=('pack','consume'))
    parser.add_argument('--app',type=Path,required=True)
    parser.add_argument('--out',type=Path)
    parser.add_argument('--artifact-id')
    parser.add_argument('--artifact-digest')
    parser.add_argument('--producer-attempt')
    args=parser.parse_args()
    if args.mode=='pack':
        pack(args.app.resolve(),args.out)
    else:
        consume(args.app.resolve(),args.artifact_id,args.artifact_digest,args.producer_attempt)
