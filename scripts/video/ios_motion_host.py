"""Read-only pre-install Simulator readiness and failure-only host observations.

The public simctl app-list probe is not installation authority. Its output never
supplies a bundle path, PID, kernel hash, or success receipt. The exact fresh
get_app_container lookup in MotionInstallObserver remains mandatory and bounded.
"""
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryFile
import time

from ios_capture_supervisor import stop_process

SETTINGS='com.apple.Preferences'
PACKAGE='eugggeneee.journal'
MAX_OUTPUT=1024*1024
# Retain the entire original static help allowance as a reservation; the actual
# fresh registry proof now has a hard 25s shared wall budget in each stage.
READINESS_BUDGET=30.0
STATIC_HELP_RESERVATION=5.0
REGISTRY_BUDGET=READINESS_BUDGET-STATIC_HELP_RESERVATION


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


def probe(command,timeout):
    started=time.monotonic()
    result={'command':command,'timeoutSeconds':timeout}
    output=b''
    try:
        reply=run_command(command,timeout)
        output=reply.stdout
        result.update(returncode=reply.returncode,stdoutBytes=len(output),
                      stdoutSHA256=hashlib.sha256(output).hexdigest(),
                      stderrBytes=len(reply.stderr))
        # Registry presence tokens must come from successful stdout only.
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
    if not isinstance(device,str) or not re.fullmatch(r'[A-Fa-f0-9]{8}(?:-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}',device):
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


@dataclass(frozen=True)
class ListAppsToolchain:
    """In-memory selected tool identity only, never command capability or app authority."""
    developer: str
    xcrun: str
    simctl: str
    xcrun_identity: tuple
    simctl_identity: tuple
    receipt_sha256: str


def file_identity(path):
    stat=Path(path).stat()
    return (stat.st_dev,stat.st_ino,stat.st_size,stat.st_mtime_ns)


def selected_path(raw,*,directory):
    value=raw.decode('utf-8').strip()
    path=Path(value)
    if not value or '\0' in value or '\n' in value or not path.is_absolute():
        raise ValueError('Missing absolute selected native toolchain path')
    path=path.resolve(strict=True)
    if not (path.is_dir() if directory else path.is_file() and os.access(path,os.X_OK)):
        raise ValueError('Missing selected native toolchain entry')
    return str(path)


def bind_listapps_toolchain(out):
    """Pin the selected public CLI before boot; prove its capability live.

    Same isolated worker and capture invocation. The existing workflow/consumer
    already verify Xcode26.3 and SDK26.2; freeze that selected developer directory.
    Static help itself timed out before boot in both H7 workers, although exact
    tool discovery succeeded. H5 actually ran this public listapps command twice
    successfully. Each fresh live command, not this pin, must prove capability
    and exact-device registry readiness before installation. No cached registry.
    """
    path=out/'ios-listapps-toolchain.json'
    report={'schema':2,'diagnosticOnly':True,'stage':'before-simulator-boot',
            'toolchainVerified':False,'capabilityProvenByFreshRegistry':False,
            'staticHelpReservationSeconds':STATIC_HELP_RESERVATION}
    try:
        selection,raw=probe(['xcode-select','-p'],5)
        report['developerSelection']=selection
        if selection.get('returncode')!=0:
            raise RuntimeError('Native simctl toolchain has no selected Xcode')
        developer=selected_path(raw,directory=True)
        # Ordinary Xcode developer-directory selection, not changed simulator
        # permissions. Keep the previously verified exact Xcode; no fallback.
        os.environ['DEVELOPER_DIR']=developer
        report['developerDirectory']=developer
        xcrun_path=shutil.which('xcrun')
        if xcrun_path is None:raise RuntimeError('Native simctl toolchain lacks xcrun')
        xcrun=selected_path(os.fsencode(xcrun_path),directory=False)
        lookup,raw=probe(['xcrun','--find','simctl'],5)
        report['simctlLookup']=lookup
        if lookup.get('returncode')!=0:
            raise RuntimeError('Native simctl toolchain lacks pinned simctl')
        simctl=selected_path(raw,directory=False)
        if not Path(simctl).is_relative_to(Path(developer)):
            raise ValueError('Native simctl is outside the selected Xcode')
        xcrun_identity=file_identity(xcrun);simctl_identity=file_identity(simctl)
        report.update(xcrunPath=xcrun,simctlPath=simctl,xcrunIdentity=list(xcrun_identity),
                      simctlIdentity=list(simctl_identity))
        report['toolchainVerified']=True
        write(path,report)
    except Exception as error:
        report.update(toolchainVerified=False,error=repr(error))
        try:write(path,report)
        except Exception as diagnostic:error.add_note('Could not retain preboot toolchain failure: '+repr(diagnostic))
        else:
            try:write(out/'ios-listapps-toolchain-host.json',dict(diagnosticOnly=True,host=host_resources()))
            except Exception as diagnostic:error.add_note('Could not retain preboot host resources: '+repr(diagnostic))
        raise
    return ListAppsToolchain(developer,xcrun,simctl,xcrun_identity,simctl_identity,
                             hashlib.sha256(path.read_bytes()).hexdigest())


def toolchain_identity_matches(toolchain):
    # No static subprocess after boot and no capability loaded from disk.
    xcrun_path=shutil.which('xcrun')
    return (os.environ.get('DEVELOPER_DIR')==toolchain.developer and xcrun_path is not None and
            str(Path(xcrun_path).resolve(strict=True))==toolchain.xcrun and
            file_identity(toolchain.xcrun)==toolchain.xcrun_identity and
            file_identity(toolchain.simctl)==toolchain.simctl_identity)


def preflight(out,device,toolchain,*,stage='launch'):
    """Fresh exact-device public capability and registry proof; <=25s each."""
    _check_device(device)
    if stage not in ('launch','tour'):
        raise ValueError('Unknown iOS readiness stage')
    if not isinstance(toolchain,ListAppsToolchain):
        raise ValueError('Missing current preboot listapps toolchain binding')
    deadline=time.monotonic()+REGISTRY_BUDGET
    report={'schema':2,'diagnosticOnly':True,'device':device,'stage':stage,
            'toolchainReceiptSHA256':toolchain.receipt_sha256,'toolchainProbeStage':'before-simulator-boot',
            'staticHelpReservationSeconds':STATIC_HELP_RESERVATION,'registryBudgetSeconds':REGISTRY_BUDGET,
            'toolchainIdentityVerified':False,'toolchainIdentityAfterRegistryVerified':False,
            'capabilityProvenByFreshRegistry':False,'readiness':False}
    try:report['toolchainIdentityVerified']=toolchain_identity_matches(toolchain)
    except (OSError,ValueError,RuntimeError) as error:report['toolchainIdentityError']=type(error).__name__
    remaining=min(REGISTRY_BUDGET,deadline-time.monotonic())
    if report['toolchainIdentityVerified'] and remaining>0:
        report['registry']=registry(device,remaining)
        query=report['registry']
        # Same selected tools before AND after the actual command. Neither a
        # preboot receipt nor a previous positive registry gives capability.
        try:report['toolchainIdentityAfterRegistryVerified']=toolchain_identity_matches(toolchain)
        except (OSError,ValueError,RuntimeError) as error:report['toolchainIdentityAfterRegistryError']=type(error).__name__
        # A fresh disposable device must initially lack Journal. The tour
        # deliberately reinstalls it, so the prior launch app may be present
        # (or absent after an earlier failed install). Neither token is an
        # installed-app receipt; only a successful live exact-device query
        # within the original reserved budget can prove readiness/capability.
        report['readiness']=(report['toolchainIdentityAfterRegistryVerified'] and
                             query.get('command')==['xcrun','simctl','listapps',device] and
                             query.get('returncode')==0 and query.get('settingsToken') is True and
                             isinstance(query.get('journalToken'),bool) and
                             (stage=='tour' or not query['journalToken']) and time.monotonic()<=deadline)
        report['capabilityProvenByFreshRegistry']=report['readiness']
    report['host']=host_resources()
    write(out/('ios-readiness.json' if stage=='launch' else 'ios-tour-readiness.json'),report)
    if not report['readiness']:
        raise RuntimeError('Native simulator app registry not ready before Journal '+stage+' installation')
    print('Fresh public exact-device app registry capability and readiness proven before Journal '+stage+' install; no install receipt created.',flush=True)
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
