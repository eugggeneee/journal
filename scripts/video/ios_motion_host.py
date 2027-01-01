"""Read-only pre-install Simulator readiness and failure-only host observations.

The public simctl app-list probe is not installation authority. Its output never
supplies a bundle path, PID, kernel hash, or success receipt. The exact fresh
get_app_container lookup in MotionInstallObserver remains mandatory and bounded.
"""
import hashlib
import json
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryFile
import time

from ios_capture_supervisor import stop_process

SETTINGS='com.apple.Preferences'
PACKAGE='eugggeneee.journal'
MAX_OUTPUT=1024*1024


def run_command(command,timeout):
    # No inherited pipes or unbounded context-manager wait on a bad host.
    # Never signal a foreign process, restart CoreSimulator, or change TCC.
    if timeout<=0:
        raise subprocess.TimeoutExpired(command,timeout)
    with TemporaryFile() as stdout,TemporaryFile() as stderr:
        proc=subprocess.Popen(command,stdout=stdout,stderr=stderr,start_new_session=True)
        try:
            code=proc.wait(timeout=timeout)
        except BaseException as error:
            try:
                stop_process(proc,force_group=True)
            except Exception as cleanup:
                error.add_note('Scoped diagnostic subprocess cleanup unconfirmed: '+repr(cleanup))
            raise
        stdout.seek(0);stderr.seek(0)
        output=stdout.read(MAX_OUTPUT+1);errors=stderr.read(MAX_OUTPUT+1)
        if len(output)>MAX_OUTPUT or len(errors)>MAX_OUTPUT:
            raise ValueError('Native diagnostic output exceeded bounded size')
        return subprocess.CompletedProcess(command,code,output,errors)


def probe(command,timeout,*,help_output=False):
    started=time.monotonic()
    result={'command':command,'timeoutSeconds':timeout}
    output=b''
    try:
        reply=run_command(command,timeout)
        output=reply.stdout
        result.update(returncode=reply.returncode,stdoutBytes=len(output),
                      stdoutSHA256=hashlib.sha256(output).hexdigest(),
                      stderrBytes=len(reply.stderr))
        # Only command help may legitimately be printed on stderr.
        # Registry presence tokens must come from the successful stdout.
        if help_output:
            output+=b'\n'+reply.stderr
    except (OSError,subprocess.SubprocessError,ValueError,RuntimeError) as error:
        result.update(error=type(error).__name__)
        if getattr(error,'__notes__',None):
            result['cleanupErrors']=list(error.__notes__)
    result['elapsedSeconds']=round(time.monotonic()-started,6)
    return result,output


def host_resources():
    # Only public aggregate host resource counters, not environment variables,
    # arbitrary process arguments, user records, logs or desktop pixels.
    result={'scope':'host-read-only'}
    for name,command in [('capacity',['sysctl','-n','hw.ncpu','hw.memsize','vm.loadavg']),
                         ('memory',['vm_stat'])]:
        info,raw=probe(command,2)
        if info.get('returncode')==0:
            info['observed']=raw[:4096].decode('utf-8',errors='replace')
        result[name]=info
    return result


def _token(data,bundle):
    # The SDK-specific listapps output format is not installation authority.
    # Detect only an exact known system/app ID token in a successful response.
    return bool(re.search(rb'(?<![A-Za-z0-9_.-])'+re.escape(bundle.encode())+
                          rb'(?![A-Za-z0-9_.-])',data))


def _check_device(device):
    if not re.fullmatch(r'[A-Fa-f0-9]{8}(?:-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}',device):
        raise ValueError('Expected exact disposable simulator UDID')


def registry(device,timeout):
    _check_device(device)
    result,raw=probe(['xcrun','simctl','listapps',device],timeout)
    okay=result.get('returncode')==0
    result.update(settingsToken=okay and _token(raw,SETTINGS),
                  journalToken=okay and _token(raw,PACKAGE))
    # No full app registry or unverified path retained or used for proof.
    return result


def write(path,data):
    with path.open('x',encoding='utf-8') as stream:
        json.dump(data,stream,indent=2,sort_keys=True)
        stream.write('\n')


def preflight(out,device,*,stage='launch'):
    """One exact registry probe before each Journal installation/reinstall."""
    _check_device(device)
    if stage not in ('launch','tour'):
        raise ValueError('Unknown iOS readiness stage')
    deadline=time.monotonic()+30
    # Apple's public CLI reference directs users to the installed SDK's
    # command-specific help. Do not assume a hidden subcommand exists.
    help_info,raw=probe(['xcrun','simctl','help','listapps'],5,help_output=True)
    report={'diagnosticOnly':True,'device':device,'stage':stage,'help':help_info,'readiness':False}
    remaining=deadline-time.monotonic()
    if help_info.get('returncode')==0 and b'listapps' in raw.lower() and remaining>0:
        report['registry']=registry(device,remaining)
        query=report['registry']
        # A fresh disposable device must initially lack Journal. The tour
        # deliberately reinstalls it, so the prior launch app may be present
        # (or absent after an earlier failed install). Neither token is proof.
        report['readiness']=(query.get('returncode')==0 and query['settingsToken'] and
                             (stage=='tour' or not query['journalToken']) and time.monotonic()<=deadline)
    report['host']=host_resources()
    write(out/('ios-readiness.json' if stage=='launch' else 'ios-tour-readiness.json'),report)
    if not report['readiness']:
        raise RuntimeError('Native simulator app registry not ready before Journal '+stage+' installation')
    print('Public exact-device app registry responsive before Journal '+stage+' install; no install receipt created.',flush=True)
    return report


def authority_timeout(error,device):
    return (isinstance(error,subprocess.TimeoutExpired) and isinstance(error.cmd,(list,tuple)) and
            list(error.cmd)==['xcrun','simctl','get_app_container',device,PACKAGE,'app'])


def capture_install_observation(out,device,report,*,include_host):
    """Persist timing only AFTER HTTP rejection, before optional host probes."""
    try:
        _check_device(device)
        write(out/'ios-tour-install-observation.json',dict(report, diagnosticOnly=True,device=device))
    except Exception as diagnostic:
        print('Could not retain failed install stage timing:',repr(diagnostic),flush=True)
        return
    if include_host:
        try:
            write(out/'ios-tour-install-observation-host.json',dict(diagnosticOnly=True,device=device,
                                                                  host=host_resources()))
        except Exception as diagnostic:
            print('Could not retain failed install host resources:',repr(diagnostic),flush=True)


def capture_timeout(out,device,stage,error):
    """A bounded failure-only observation AFTER the authoritative deadline.

    No retry of the failed lookup, no alternate authority or extended budget.
    The separate listapps result only distinguishes registry responsiveness.
    """
    if not authority_timeout(error,device) or stage not in ('launch','tour'):
        return
    try:
        report={'diagnosticOnly':True,'device':device,'stage':stage,
                'authorityCommand':list(error.cmd),'authorityTimeoutSeconds':error.timeout,
                'host':host_resources(),'registry':registry(device,10)}
        write(out/f'ios-{stage}-authority-timeout.json',report)
    except Exception as diagnostic:
        print('Could not retain read-only iOS host diagnostics:',repr(diagnostic),flush=True)
