"""Actual host admission/diagnostics after SDK+AVD creation, before cold boot.

This does not predict absence of Android ANR. In particular, PSI is an
observation, not a threshold or a substitute for the native gates.
"""
import json
import os
from pathlib import Path, PurePosixPath
import re
import subprocess


def optional(path):
    try:
        return path.read_text().strip()
    except FileNotFoundError:
        return None


def collect(proc, groups, cpus):
    result = dict(affinity=sorted(cpus), effectiveCpuCapacity=None,
                  memAvailableKiB=None, memTotalKiB=None,
                  pressure={}, cgroups=[], errors=[])
    errors = result['errors']
    try:
        memory = (proc/'meminfo').read_text()
        for field, key in (('MemAvailable', 'memAvailableKiB'), ('MemTotal', 'memTotalKiB')):
            match = re.search(rf'(?m)^{field}:\s+(\d+)\s+kB$', memory)
            if not match:
                raise ValueError(f'Missing real {field}')
            result[key] = int(match[1])
        # Same 4 GiB guest plus 2 GiB of host memory required by android_host.sh.
        if result['memAvailableKiB'] < 6*1024*1024:
            errors.append('Less than 6 GiB host MemAvailable immediately before AVD boot')
    except (OSError, ValueError) as exc:
        errors.append(f'Host memory unavailable: {exc}')
    for resource in ('cpu','memory','io'):
        try:
            result['pressure'][resource] = optional(proc/'pressure'/resource)
        except OSError as exc:
            result['pressure'][resource] = None
            errors.append(f'Cannot read {resource} PSI: {exc}')

    try:
        # The standard Linux runner uses cgroup v2. Prove the live process'
        # hierarchy exists; a nominal 4-CPU VM is not necessarily available
        # to a restricted child cgroup. Read all ancestors, not just the leaf.
        if not (groups/'cgroup.controllers').is_file():
            raise ValueError('Expected mounted cgroup v2 hierarchy')
        paths = re.findall(r'(?m)^0::(/[^\n]*)$', (proc/'self'/'cgroup').read_text())
        if len(paths) != 1:
            raise ValueError('Expected one unified process cgroup')
        relative = PurePosixPath(paths[0]).relative_to('/')
        if '..' in relative.parts:
            raise ValueError('Invalid process cgroup path')
        group = groups/relative
        if not group.is_dir():
            raise ValueError('Live cgroup directory missing')
        capacity = len(cpus)
        while True:
            row = {'path': str(group.relative_to(groups))}
            for name in ('cpu.max','cpu.stat','cpuset.cpus.effective','memory.max','memory.current'):
                row[name] = optional(group/name)
            result['cgroups'].append(row)
            if row['cpu.max'] is not None:
                quota, period = row['cpu.max'].split()
                if not period.isdecimal() or int(period) <= 0:
                    raise ValueError('Invalid cgroup CPU period')
                if quota != 'max':
                    if not quota.isdecimal() or int(quota) <= 0:
                        raise ValueError('Invalid cgroup CPU quota')
                    capacity = min(capacity, int(quota)/int(period))
            if group == groups:
                break
            group = group.parent
        result['effectiveCpuCapacity'] = capacity
        if capacity < 4:
            errors.append(f'Only {capacity} effective host CPUs; native recipe needs four')
    except (OSError, ValueError) as exc:
        errors.append(f'Effective host CPU capacity unavailable: {exc}')
    return result


def kvm(binary):
    result = {'deviceAccessible': os.access('/dev/kvm',os.R_OK|os.W_OK), 'usable': False}
    try:
        probe = subprocess.run([str(binary),'-accel-check'],capture_output=True,text=True,timeout=20)
        result.update(returncode=probe.returncode,stdout=probe.stdout,stderr=probe.stderr)
        # Android's documented Linux -accel-check reports status 0 and an
        # installed/usable KVM. Do not silently accept a software fallback.
        output=probe.stdout+'\n'+probe.stderr
        result['usable'] = (result['deviceAccessible'] and probe.returncode == 0
                            and bool(re.search(r'(?m)^0\s*$',output))
                            and bool(re.search(r'KVM[^\n]*\binstalled and usable\b',output,re.I)))
    except (OSError, subprocess.SubprocessError) as exc:
        result['error'] = str(exc)
    return result


def os_release(path):
    raw=path.read_text()
    values=dict((k,v.strip('"')) for k,v in re.findall(r'(?m)^(ID|VERSION_ID)=(.+)$',raw))
    return values


def main():
    if os.getenv('GITHUB_ACTIONS') != 'true' or os.getenv('RUNNER_ENVIRONMENT') != 'github-hosted':
        raise SystemExit('Expected disposable GitHub-hosted runner')
    report = collect(Path('/proc'),Path('/sys/fs/cgroup'),os.sched_getaffinity(0))
    report.update(kernel=os.uname().release, image=os.getenv('ImageOS'),
                  imageVersion=os.getenv('ImageVersion'))
    try:
        report['osRelease'] = os_release(Path('/etc/os-release'))
        if report['osRelease'] != {'ID':'ubuntu','VERSION_ID':'24.04'}:
            report['errors'].append('Expected actual Ubuntu 24.04 standard runner')
    except OSError as exc:
        report['errors'].append(f'Actual runner OS unavailable: {exc}')
    report['kvm'] = kvm(Path(os.environ['ANDROID_HOME'])/'emulator'/'emulator')
    if not report['kvm']['usable']:
        report['errors'].append('SDK KVM acceleration check failed')
    print('Immediate preboot host admission (PSI is diagnostic):')
    print(json.dumps(report,sort_keys=True,indent=2),flush=True)
    if report['errors']:
        raise SystemExit('Android preboot host capacity/acceleration not verified')


if __name__ == '__main__':
    main()
