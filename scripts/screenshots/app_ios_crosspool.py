"""One real native recovery, after bounded CoreSimulator readiness.

No fixture, native recorder, screenshot, installed receipt or test assertion
is replaced. The scoped subprocess adapters only bound the same argv.
"""
from __future__ import annotations

from contextlib import contextmanager
import importlib
import json
import os
from pathlib import Path
import platform
import signal
import subprocess
import time

import app_ios_intel_direct as direct

RUNTIME='com.apple.CoreSimulator.SimRuntime.iOS-26-2'
DEVICE='com.apple.CoreSimulator.SimDeviceType.iPhone-17'
HOSTS={'macos-15':('arm64','ARM64'),'macos-26-intel':('x86_64','X64')}
READINESS_SECONDS=600


def bounded(args,*,timeout,text=False,stdout=None,stderr=None,check=False):
    """Bound the whole invoked xcrun process group, retaining real output."""
    if timeout<=0:raise subprocess.TimeoutExpired(args,timeout)
    with subprocess.Popen(args,stdout=stdout,stderr=stderr,text=text,start_new_session=True) as proc:
        try:
            out,err=proc.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            try:os.killpg(proc.pid,signal.SIGKILL)
            except ProcessLookupError:pass
            proc.communicate(timeout=10)
            raise
        result=subprocess.CompletedProcess(args,proc.returncode,out,err)
        if check:result.check_returncode()
        return result


def metadata(args,timeout):
    return json.loads(bounded(args,timeout=timeout,text=True,stdout=subprocess.PIPE,check=True).stdout)


def ready(*,clock=time.monotonic,read=metadata):
    """One exact metadata-timeout repeat, no devices or fixtures are created."""
    deadline=clock()+READINESS_SECONDS
    retried=False
    def query(category,limit):
        nonlocal retried
        command=['xcrun','simctl','list','-j',category]
        while True:
            remaining=min(limit,deadline-clock())
            if remaining<=0:raise subprocess.TimeoutExpired(command,READINESS_SECONDS)
            try:return read(command,remaining)
            except subprocess.TimeoutExpired as e:
                if retried or e.cmd!=command or deadline-clock()<=0:raise
                retried=True
                print('Cold read-only CoreSimulator metadata timeout; one bounded repeat.',flush=True)
    runtimes=query('runtimes',240)
    matches=[r for r in runtimes['runtimes'] if r.get('identifier')==RUNTIME
             and r.get('version')=='26.2' and r.get('isAvailable') is True
             and any(t.get('identifier')==DEVICE and t.get('name')=='iPhone 17'
                     for t in r.get('supportedDeviceTypes',[]))]
    if len(matches)!=1:raise ValueError('Exact available iPhone17/iOS26.2 runtime not found')
    types=query('devicetypes',120)
    if sum(t.get('identifier')==DEVICE and t.get('name')=='iPhone 17' for t in types['devicetypes'])!=1:
        raise ValueError('Exact native iPhone17 device type not found')
    print('CoreSimulator ready: exact available iPhone17/iOS26.2 runtime and type.',flush=True)


def verify_runner():
    label=os.environ.get('JOURNAL_SHARD3_RUNNER')
    if (platform.system()!='Darwin' or HOSTS.get(label)!=(platform.machine(),os.environ.get('RUNNER_ARCH'))
            or os.environ.get('GITHUB_RUN_ATTEMPT')!='1'):
        raise ValueError('Expected exact designated native first-attempt runner')
    ver=bounded(['xcodebuild','-version'],timeout=60,text=True,stdout=subprocess.PIPE,check=True).stdout.splitlines()
    if ver!=['Xcode 26.3','Build version 17C529']:
        raise ValueError('Expected exact Xcode 26.3 build 17C529')
    ready()


def command_limit(args):
    """Only real commands emitted by the immutable recorder/evidence modules."""
    args=list(args)
    if args==['xcrun','simctl','list','--json']:return 300,False
    if args in (['xcrun','simctl','list','devices','--json'],
                ['xcrun','simctl','list','devicetypes','--json']):return 120,False
    if args==['xcode-select','-p']:return 30,False
    if args[:2]==['open','-a']:return 120,False
    if args[:2]!=['xcrun','simctl']:return None
    op=args[2]
    if op in ('create','boot'):return 180,False
    if op in ('spawn','status_bar','get_app_container'):return 120,False
    if op=='bootstatus':return 720,False
    if op=='io' and len(args)>4 and args[4]=='screenshot':return 130,False
    if op in ('shutdown','delete'):return 120,True
    raise ValueError('Unexpected native simulator operation; no unbounded fallback')


class Scoped:
    """Replace only module-local subprocess references for a real capture."""
    def __init__(self,deadline,clock=time.monotonic,invoke=bounded):
        self.deadline=deadline;self.clock=clock;self.invoke=invoke

    def __getattr__(self,key):return getattr(subprocess,key)

    def call(self,args,*,timeout=None,**kwargs):
        rule=command_limit(args)
        if rule is None:return None
        limit,cleanup=rule
        if not cleanup:limit=min(limit,self.deadline-self.clock())
        if timeout is not None:limit=min(limit,timeout)
        return self.invoke(args,timeout=limit,**kwargs)

    def check_output(self,args,**kwargs):
        result=self.call(args,stdout=subprocess.PIPE,check=True,**kwargs)
        return subprocess.check_output(args,**kwargs) if result is None else result.stdout

    def run(self,args,**kwargs):
        result=self.call(args,**kwargs)
        return subprocess.run(args,**kwargs) if result is None else result


def install_scoped(original_install):
    @contextmanager
    def install(record,supervisor,state,phase,global_deadline,*,clock=time.monotonic):
        deadline=min(global_deadline,clock()+direct.PHASE_SECONDS[phase])
        evidence=importlib.import_module('app_ios_evidence')
        if Path(evidence.__file__).resolve().parent!=Path(record.__file__).resolve().parent:
            raise ValueError('Wrong immutable native receipt module')
        with direct.install_direct(original_install)(record,supervisor,state,phase,global_deadline,clock=clock):
            old_record,old_evidence=record.subprocess,evidence.subprocess
            try:
                adapter=Scoped(deadline,clock)
                record.subprocess=evidence.subprocess=adapter
                yield
            finally:
                record.subprocess,evidence.subprocess=old_record,old_evidence
    return install


def main():
    verify_runner()
    spm=direct.phase_capture.spm
    original,phases,global_seconds=spm.install_guard,spm.PHASE_BUDGETS,spm.GLOBAL_CAPTURE_BUDGET
    try:
        spm.PHASE_BUDGETS=dict(direct.PHASE_SECONDS)
        spm.GLOBAL_CAPTURE_BUDGET=direct.GLOBAL_SECONDS
        spm.install_guard=install_scoped(original)
        direct.phase_capture.main()
    finally:
        spm.install_guard,spm.PHASE_BUDGETS,spm.GLOBAL_CAPTURE_BUDGET=original,phases,global_seconds


if __name__=='__main__':main()
