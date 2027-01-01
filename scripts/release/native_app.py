"""Install real generated hosts; prove clean start or in-place data migration.

All state is synthetic in freshly provisioned GitHub machines. Only the test
entry point writes receipts. A foreground bridge call must round-trip; no mocks.
"""
import argparse
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import time

if __package__:
    from . import native_android
else:
    import native_android

ROOT = Path(__file__).resolve().parents[2]
BASE = '6868ca43bcaceeb7ead88cedcacc6f906d4f836b'  # published beta.28
PKG = 'eugggeneee.journal'
PROFILES = {'pixel_6': 'android', 'pixel_tablet': 'android', 'iPhone': 'ios', 'iPad': 'ios'}
# Only feature-owned archives from the exact published beta.28 predecessor.
RETIRED_ANDROID = ('journal.widgets.v2','journal.widgets.v2.refresh','journal.widgets','journal.widgets.refresh')
ANDROID_FIXTURE_FILES = tuple(name+suffix for name in RETIRED_ANDROID for suffix in ('.xml','.xml.bak'))
ANDROID_NEIGHBOR = 'journal.native-gate.keep.xml'


def run(*args, cwd=ROOT, timeout=60):
    return subprocess.run(list(map(str,args)), cwd=cwd, check=True, text=True,
                          stdout=subprocess.PIPE, timeout=timeout).stdout.strip()


def stages(device):
    return [('baseline', ROOT/'baseline'), ('upgrade', ROOT)] if device in ('pixel_6', 'iPhone') else [('clean', ROOT)]


def nonce():
    n = os.environ['NATIVE_GATE_NONCE']
    if not re.fullmatch(r'[0-9]+-[0-9]+', n):
        raise ValueError('Missing run/attempt nonce')
    return n


def prepare(device):
    system = PROFILES[device]
    if system == 'android':
        run('sdkmanager','--install','build-tools;37.0.0',timeout=300)
    for stage, root in stages(device):
        if stage == 'baseline' and run('git','rev-parse','HEAD',cwd=root) != BASE:
            raise RuntimeError('Unexpected migration baseline')
        shutil.copyfile(ROOT/'scripts/release/native_probe.dart',root/'lib/native_gate.dart')
        run('python3','scripts/project/create_native.py','--platforms',system,cwd=root,timeout=600)
        run('flutter','pub','get','--enforce-lockfile',cwd=root,timeout=600)
        run('python3',f'scripts/icons/setup_{system}.py',cwd=root,timeout=360)
        if system == 'android' and stage != 'baseline':
            native_android.inject_eligibility_probe(root,ROOT/'scripts/release/AndroidTrackingEligibility.java')
        target = ['apk','--target-platform','android-x64'] if system=='android' else ['ios','--simulator']
        subprocess.run(['flutter','build',*target,'--debug','--no-pub','--target','lib/native_gate.dart',
                         '--build-number', '1' if stage=='baseline' else '2',
                         f'--dart-define=NATIVE_GATE_STAGE={stage}',f'--dart-define=NATIVE_GATE_NONCE={nonce()}',
                         f"--dart-define=NATIVE_GATE_REQUIRE_PROMOTED={str(device == 'pixel_tablet').lower()}"],
                        cwd=root,check=True,timeout=1500)
    if system == 'android':
        native_android.sign_test_apks(nonce(),device,stages(device))


def simulator_type(inventory, device):
    want = 'iPhone 17' if device == 'iPhone' else 'iPad (A16)'
    choices=[]
    for runtime in inventory['runtimes']:
        if runtime.get('isAvailable') and '.SimRuntime.iOS-' in runtime['identifier']:
            for t in runtime.get('supportedDeviceTypes',[]):
                if t['name'] == want:
                    choices.append((tuple(map(int,runtime['version'].split('.'))),t['identifier'],runtime['identifier']))
    if not choices: raise RuntimeError('No available iOS runtime for '+want)
    _, t, runtime = max(choices)
    return t, runtime


def validate(record, stage, device):
    if (record.get('ok') is not True or record.get('nonce') != nonce() or
        record.get('stage') != stage or record.get('os') != PROFILES[device] or
        (record.get('trackingSupported') is not None if stage=='baseline' else
         type(record.get('trackingSupported')) is not bool)):
        raise ValueError('App native result mismatch: '+repr(record))
    if PROFILES[device] == 'android' and stage != 'baseline':
        proof=record.get('androidEligibility') or {}
        expected_sdk=37 if device=='pixel_tablet' else 36
        if (proof.get('sdk')!=expected_sdk or not isinstance(proof.get('buildId'),str) or not proof['buildId'] or
                any(proof.get(k) is not True for k in ('manifestPromotion','ordinaryPermission','ordinaryEnabled','modernFields','distinctControl')) or
                type(proof.get('channelImportance')) is not int or proof['channelImportance']<=1 or
                any(type(proof.get(k)) is not bool for k in ('eligibleShape','legacyEligible','promotionPermission','productionEligibility','productionPermission')) or
                proof['productionEligibility']!=proof['eligibleShape'] or proof['productionPermission']!=proof['promotionPermission']):
            raise ValueError('Unproven Android framework capability: '+repr(proof))
        eligible=proof['eligibleShape'] and proof['promotionPermission']
        if (not proof['eligibleShape'] and not proof['legacyEligible']) or (device=='pixel_tablet' and not eligible):
            raise ValueError('Android framework rejection without required positive control: '+repr(proof))
        if record.get('trackingSupported') is not True or record.get('trackingPosted') is not eligible:
            raise ValueError('Android lifecycle disagrees with independently observed eligibility')
    return record


def single_emulator(devices):
    lines=devices.splitlines()
    if len(lines)!=2 or lines[0].strip()!='List of devices attached':
        raise RuntimeError('Expected exactly one fresh AVD: '+repr(devices))
    match=re.fullmatch(r'(emulator-[0-9]+)\s+device',lines[1].strip())
    if not match: raise RuntimeError('Unexpected ADB device state: '+lines[1])
    return match[1]


def require_android_health(adb):
    events=adb('logcat','-b','events','-d','-v','threadtime','-s','am_anr','am_crash',timeout=12)
    if re.search(r'\bam_anr\s*:|\bam_crash\s*:.*(?<![.\w])'+re.escape(PKG)+r'(?:[:,\]])',events):
        raise RuntimeError('AVD ANR or Journal crash; not accepting native evidence: '+events)


def require_package_state(adb, installed):
    # pm may emit diagnostic text with a zero exit status. Never interpret it as absence.
    raw=adb('shell','pm','list','packages',PKG,timeout=12).splitlines()
    if any(not re.fullmatch(r'package:[\w.]+',p) for p in raw) or (('package:'+PKG in raw) != installed):
        raise RuntimeError('Unexpected prior Android installation: '+repr(raw))


def native_preferences(adb, *, seed):
    # This is called only on the fresh CI-owned debug AVD after receipt and
    # force-stop. Never read old personal files: overwrite exact legacy fixture
    # names with synthetic XML and check deletion, preserving a nearby control.
    content='<map><string name="nativeGate">'+nonce()+'</string></map>'
    quote=shlex.quote
    files=[*ANDROID_FIXTURE_FILES,ANDROID_NEIGHBOR]
    commands=['set -eu','test ! -L shared_prefs','test -d shared_prefs','cd shared_prefs']
    if seed:
        commands+=['test ! -e '+quote(ANDROID_NEIGHBOR),'test ! -L '+quote(ANDROID_NEIGHBOR)]
        for name in files:
            commands+=['test ! -L '+quote(name), 'printf %s '+quote(content)+' > '+quote(name)]
        for name in files:
            commands+=['test -f '+quote(name),'test "$(cat '+quote(name)+')" = '+quote(content)]
    else:
        for name in ANDROID_FIXTURE_FILES:
            commands+=['test ! -e '+quote(name),'test ! -L '+quote(name)]
        commands+=['test -f '+quote(ANDROID_NEIGHBOR),'test ! -L '+quote(ANDROID_NEIGHBOR),
                   'test "$(cat '+quote(ANDROID_NEIGHBOR)+')" = '+quote(content)]
    commands+=["printf 'ok\\n'"]
    checked=adb('shell',f'run-as {PKG} sh -c '+quote('; '.join(commands)),timeout=30)
    if checked!='ok': raise RuntimeError('Native preference '+('seed' if seed else 'migration')+' failed: '+checked)


def execute(device):
    apple=PROFILES[device]=='ios'
    udid=None
    records=[]
    try:
        if apple:
            t, runtime=simulator_type(json.loads(run('xcrun','simctl','list','--json')),device)
            udid=run('xcrun','simctl','create','Journal native '+device,t,runtime)
            run('xcrun','simctl','boot',udid)
            run('xcrun','simctl','bootstatus',udid,'-b',timeout=480)
        else:
            serial=single_emulator(run('adb','devices'))
            def adb(*args, **kwargs):
                return run('adb','-s',serial,*args,**kwargs)
            # Original cold AVD: observe a stable launcher without ANRs for 21s,
            # and check actual guest capacity and absence of an existing package.
            if os.environ.get('JOURNAL_AVD_CORES')!='3': raise RuntimeError('Expected capacity gate')
            run('python3','scripts/acceptance/android_ready.py','--serial',serial,timeout=180)
            signer=native_android.read_verified_signers(native_android.receipt_path(nonce(),device),nonce(),device,stages(device))
        for stage, root in stages(device):
            filename=f'journal-native-{nonce()}-{stage}.json'
            if apple:
                app=root/'build/ios/iphonesimulator/Runner.app'
                # Flutter 3.50.3 IOSSimulator.startApp installs a prebuilt .app
                # exactly once, then launches it. The cold runner needs no DevFS
                # or repeated install and --no-resident leaves the app running.
                run('flutter','run','-d',udid,'--no-pub','--no-hot','--no-resident','--no-publish-port',
                    '--use-application-binary='+str(app),'--target','lib/native_gate.dart',
                    f'--dart-define=NATIVE_GATE_STAGE={stage}',f'--dart-define=NATIVE_GATE_NONCE={nonce()}',
                    cwd=root,timeout=300)
                container=Path(run('xcrun','simctl','get_app_container',udid,PKG,'data'))
            else:
                apk=root/'build/app/outputs/flutter-apk/app-debug.apk'
                # Recheck the exact bytes/signing identity immediately before each install.
                native_android.read_verified_signers(native_android.receipt_path(nonce(),device),nonce(),device,stages(device))
                require_package_state(adb,stage=='upgrade')
                require_android_health(adb)
                install=adb('install',*(['-r'] if stage=='upgrade' else []),'-g',apk,timeout=180)
                if 'Success' not in install.splitlines(): raise RuntimeError('Install failed: '+install)
                require_package_state(adb,True)
                launch=adb('shell','am','start','-W','-n',PKG+'/.Icon_default')
                if 'Status: ok' not in launch: raise RuntimeError(launch)
            end=time.monotonic()+240
            while time.monotonic()<end:
                if apple:
                    path=container/'tmp'/filename
                    if path.is_file(): data=path.read_text(); break
                else:
                    found=adb('shell','run-as',PKG,'find','.', '-name',filename).splitlines()
                    if len(found)==1:
                        data=adb('exec-out','run-as',PKG,'cat',found[0]); break
                time.sleep(1)
            else: raise RuntimeError(f'Missing device receipt: {device}/{stage}')
            records.append(validate(json.loads(data),stage,device))
            if apple:
                run('xcrun','simctl','terminate',udid,PKG)
            else:
                require_android_health(adb)
                adb('shell','am','force-stop',PKG)
                if stage in ('baseline','upgrade'):
                    native_preferences(adb,seed=stage=='baseline')
                    records[-1]['nativePreferencesSeeded' if stage=='baseline' else 'nativePreferencesMigrated']=True
        head=run('git','rev-parse','HEAD')
        if not re.fullmatch('[a-f0-9]{40}',head) or head != os.environ['EXPECTED_SHA']:
            raise RuntimeError('Unexpected source commit')
        evidence=ROOT/'evidence';evidence.mkdir(exist_ok=True)
        (evidence/(device+'.json')).write_text(json.dumps({'profile':device,'source':head,
             'baseline':BASE if len(records)==2 else None,'results':records,
             **({'androidDebugSigners':signer} if not apple else {})},indent=2)+'\n')
    finally:
        if udid:
            try: subprocess.run(['xcrun','simctl','delete',udid],timeout=30,check=False)
            except (OSError, subprocess.TimeoutExpired): pass  # Disposable hosted simulator.


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('action',choices=['prepare','run'])
    p.add_argument('device',choices=PROFILES); a=p.parse_args()
    (prepare if a.action=='prepare' else execute)(a.device)
