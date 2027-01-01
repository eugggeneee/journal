"""Read-only service admission on the exact hardened portrait AVD.

The original launcher/capacity/ANR gate still runs afterwards. This additional
window cannot succeed on a broken or restarted Android framework.
"""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import time

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'acceptance'))
from android_ready import LAUNCHER, STABLE_SECONDS

RECEIPT='android-portrait-readiness.json'
STARTUP_LOG='android-portrait-startup-errors.log'
STARTUP_ERR='android-portrait-startup-errors.stderr'
DEADLINE_SECONDS=180
MAX_SAMPLE_SECONDS=8
MAX_GAP_SECONDS=12


class UnsafeGuest(RuntimeError):
    pass


def require(ok,message):
    if not ok: raise ValueError(message)


def guest_read(adb,*args):
    return subprocess.run([*adb,'shell',*args],capture_output=True,check=True,text=True,timeout=8).stdout.strip()


def write(path,report):
    pending=path.with_suffix('.tmp')
    pending.write_text(json.dumps(report,indent=2,allow_nan=False)+'\n')
    pending.replace(path)


def observe(read,now):
    began=now();sample={'healthy':False,'checks':{}};checks=sample['checks']
    def query(name,*args):
        value=read(*args);checks[name]=value;return value
    def check_anr(name):
        try: events=query(name,'logcat','-b','events','-d','-s','am_anr')
        except (OSError,subprocess.SubprocessError) as exc:
            # Missing ANR evidence itself is never treated as an ordinary
            # transient Binder error: fail closed rather than assume no ANR.
            raise UnsafeGuest(f'Cannot verify Android ANR events: {exc}') from exc
        if re.search(r'\bam_anr\s*:',events): raise UnsafeGuest('ANR during Android startup')
        if any(line.strip() and not re.fullmatch(r'-+ (?:beginning of|switch to) events',line.strip()) for line in events.splitlines()):
            raise UnsafeGuest('Unverified Android events buffer')
    try:
        check_anr('anr')
        start_boot=query('boot','getprop','sys.boot_completed')
        pid=query('pid','pidof','system_server')
        # A registered service alone is insufficient. Real shell requests below
        # must also complete and report the current launcher/package state.
        for service in ('activity','window','package'):
            if query('service_'+service,'service','check',service)!=f'Service {service}: found':
                raise ValueError('Framework service unavailable: '+service)
        focus=query('window','dumpsys','window','displays')
        rows=[s for s in focus.splitlines() if 'mCurrentFocus=' in s]; checks['window']='\n'.join(rows)
        if any('Application Not Responding' in s for s in rows): raise UnsafeGuest('ANR window during Android startup')
        launcher=LAUNCHER.search(rows[0]) if len(rows)==1 else None
        activity=query('activity','dumpsys','activity','activities')
        resumed=[s for s in activity.splitlines() if re.search(r'(?:topResumedActivity|mResumedActivity|ResumedActivity)',s)]
        checks['activity']='\n'.join(resumed)
        packages=query('packages','pm','list','packages','eugggeneee.journal')
        if 'package:eugggeneee.journal' in packages.splitlines(): raise UnsafeGuest('Unexpected preinstalled Journal')
        end_pid=query('pidAfter','pidof','system_server');end_boot=query('bootAfter','getprop','sys.boot_completed')
        # Preboot ANRs could also have appeared during the service calls.
        check_anr('anrAfter')
        if (start_boot!='1' or end_boot!='1' or not re.fullmatch(r'\d+',pid) or end_pid!=pid or
            launcher is None or not any(LAUNCHER.search(s) and LAUNCHER.search(s)[1]==launcher[1] for s in resumed) or packages):
            raise ValueError('Android framework not ready or changed during sample')
        if now()-began>MAX_SAMPLE_SECONDS: raise ValueError('Slow framework response; reset stability window')
        sample.update(healthy=True,pid=pid,launcher=launcher[1])
    except UnsafeGuest as exc:
        sample.update(fatal=True,error=str(exc))
    except (ValueError,OSError,subprocess.SubprocessError) as exc:
        sample['error']=str(exc)
        if isinstance(exc,subprocess.CalledProcessError):
            sample.update(returncode=exc.returncode,stderr=exc.stderr or '')
    sample['at']=round(now(),6);sample['duration']=round(now()-began,6)
    return sample


def wait(read,path,now=time.monotonic,sleep=time.sleep):
    end=now()+DEADLINE_SECONDS;report={'status':'observing','samples':[]};first=None;previous=None
    while now()<end:
        one=observe(read,now);report['samples'].append(one);i=len(report['samples'])-1
        if one.get('fatal'):
            report['status']='fatal';write(path,report); raise UnsafeGuest(one['error'])
        key=(one['pid'],one['launcher']) if one['healthy'] else None
        if key is None: first=None;previous=None
        elif previous is None or key!=previous[0] or one['at']-previous[1]>MAX_GAP_SECONDS: first=i
        if key is not None: previous=(key,one['at'])
        if first is not None and one['at']-report['samples'][first]['at']>=STABLE_SECONDS and now()<=end:
            report.update(status='service-window-qualified',first=first,last=i);write(path,report);return report
        write(path,report);sleep(3)
    report['status']='timeout';write(path,report)
    raise TimeoutError('No continuous stable Android framework/launcher and package manager before install')


def confirm(read,path,report,now=time.monotonic):
    # The unmodified original android_ready.wait + capacity ran between the
    # continuous service window and this final read-only observation.
    one=observe(read,now);report['samples'].append(one)
    previous=report['samples'][report['last']]
    if not one['healthy'] or (one['pid'],one['launcher'])!=(previous['pid'],previous['launcher']):
        report['status']='changed-after-original-gate';write(path,report)
        raise UnsafeGuest('Android framework changed during original launcher/capacity admission')
    report['status']='confirmed';write(path,report);validate(report)
    return hashlib.sha256(path.read_bytes()).hexdigest()


def validate(report):
    require(report.get('status')=='confirmed','Missing verified portrait service admission')
    samples=report['samples'];first,last=report['first'],report['last']
    require(type(first) is int and type(last) is int and 0<=first<last<len(samples)-1 and not any(s.get('fatal') for s in samples),
            'Invalid portrait service observation range')
    stable=samples[first:last+1];reference=(stable[0]['pid'],stable[0]['launcher'])
    require(re.fullmatch(r'\d+',reference[0]),'Invalid system_server PID')
    for row in [*stable,samples[-1]]:
        require(row.get('healthy') is True and (row.get('pid'),row.get('launcher'))==reference and
                0<=row['duration']<=MAX_SAMPLE_SECONDS,'Lost continuous framework identity')
        values=row['checks'];focus=values['window'].splitlines();match=LAUNCHER.search(focus[0]) if len(focus)==1 else None
        require(match is not None and match[1]==reference[1] and any(LAUNCHER.search(v) and LAUNCHER.search(v)[1]==reference[1] for v in values['activity'].splitlines()),'Unverified launcher/activity observation')
        require(values['boot']==values['bootAfter']=='1' and values['pid']==values['pidAfter']==reference[0] and
            not values['packages'] and all(values['service_'+s]==f'Service {s}: found' for s in ('activity','window','package')) and
            not re.search(r'\bam_anr\s*:',values['anr']+values['anrAfter']), 'Unverified actual service/ANR observation')
    require(stable[-1]['at']-stable[0]['at']>=STABLE_SECONDS and all(0<=b['at']-a['at']<=MAX_GAP_SECONDS for a,b in zip(stable,stable[1:])) and
            samples[-1]['at']>=stable[-1]['at'],'Incomplete continuous portrait admission')


def preserve_startup_errors(adb,out):
    # Native system log only: on a fresh isolated AVD before Journal installation.
    # No clearing buffers, dismissing ANRs, restarting services or reusing frames.
    cmd=[*adb,'shell','logcat','-b','events','-b','crash','-b','system','-d','-v','threadtime','-s',
         'am_anr','am_crash','am_proc_died','AndroidRuntime:E','Watchdog:E','SystemServer:E','ActivityManager:E','PackageManager:E','WindowManager:E']
    try:
        r=subprocess.run(cmd,capture_output=True,timeout=20)
        (out/STARTUP_LOG).write_bytes(r.stdout);(out/STARTUP_ERR).write_bytes(r.stderr)
        print('Startup diagnostic logcat returncode:',r.returncode,flush=True)
    except subprocess.TimeoutExpired as exc:
        if exc.stdout is not None:(out/STARTUP_LOG).write_bytes(exc.stdout)
        if exc.stderr is not None:(out/STARTUP_ERR).write_bytes(exc.stderr)
        print('Startup native logcat timed out; partial original output retained',file=sys.stderr,flush=True)
    except OSError as exc:
        print('Unable to retain startup native logcat:',exc,file=sys.stderr,flush=True)
