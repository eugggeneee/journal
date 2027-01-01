"""Bound each simulator subprocess. Copy only real, atomically written case files."""
import argparse
import hashlib
import json
import os
import re
from uuid import UUID
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import time
from tempfile import TemporaryFile


def bounded(seconds, args):
    print(f'[{time.strftime("%H:%M:%S")}] deadline={seconds}s: {args[0]}',file=sys.stderr,flush=True)
    # A stalled simulator child must not inherit the workflow's tee or the
    # shell's command-substitution pipe. Replay only bytes already produced.
    with TemporaryFile() as output, TemporaryFile() as error:
        proc = subprocess.Popen(args, start_new_session=True, stdin=subprocess.DEVNULL,
                                stdout=output, stderr=error)
        try:
            return proc.wait(timeout=seconds)
        except subprocess.TimeoutExpired:
            print(f'::error::Timed out after {seconds}s: {args[0]}', file=sys.stderr, flush=True)
            for sig, grace in ((signal.SIGTERM, 4), (signal.SIGKILL, 1)):
                if proc.poll() is not None:
                    break
                try:
                    os.killpg(proc.pid, sig)
                except ProcessLookupError:
                    break
                except PermissionError:
                    print(f'Cleanup denied: {sig.name} for child group {proc.pid}',
                          file=sys.stderr, flush=True)
                    break
                try:
                    proc.wait(timeout=grace)
                    break
                except subprocess.TimeoutExpired:
                    continue
            return 124
        finally:
            for log, stream in ((output, sys.stdout), (error, sys.stderr)):
                pos, stop = 0, os.fstat(log.fileno()).st_size
                while pos < stop:
                    chunk = os.pread(log.fileno(), min(65536, stop-pos), pos)
                    if not chunk:
                        break
                    stream.buffer.write(chunk)
                    pos += len(chunk)
                stream.flush()


def session_container(inventory, udid, token, launched, deadline=40):
    """Only match the one boot inventory device and the newly launched process."""
    if str(UUID(token)) != token or str(UUID(udid)).lower() != udid.lower():
        raise ValueError('Invalid iPad session identity')
    pid = re.fullmatch(r'org\.journalqa\.widgets\.v2: ([1-9][0-9]*)', launched.strip())
    if not pid:
        raise ValueError('Missing simulator launch PID')
    device, = [d for runtime, devices in inventory['devices'].items() if '.iOS-27-' in runtime
               for d in devices if d.get('udid') == udid and d['name'].startswith('iPad') and d.get('isAvailable')]
    data = Path(device['dataPath']).resolve(strict=True)
    if data.name != 'data' or data.parent.name != udid:
        raise ValueError('Simulator data path mismatch')
    root = data/'Containers/Data/Application'
    if root.resolve(strict=True) != root:
        raise ValueError('Unexpected simulator application root')
    end = time.monotonic() + deadline
    while True:
        # Only inspect a non-reusable filename on the dedicated CI simulator.
        found = list(root.glob('*/Documents/journal-' + token))
        if found:
            marker, = found
            if (marker.resolve(strict=True) != marker or not marker.is_file()
                    or marker.stat().st_size > 12 or marker.read_text() != pid.group(1)):
                raise ValueError('Wrong native session marker')
            return marker.parent.parent
        if time.monotonic() >= end:
            raise TimeoutError('No matching iPad probe marker')
        time.sleep(.25)


def sync_progress(src, dst, timeout, idle):
    start=last=time.monotonic(); seen=set(); previous=None
    dst.mkdir(parents=True,exist_ok=True)

    def transfer(source,target):
        # The producer atomically publishes each source file. Do not expose a
        # half-copied destination PNG/receipt if the watcher is interrupted.
        part=target.with_name(target.name+'.part')
        shutil.copyfile(source,part);part.replace(target)

    def copy_case_file(source,target):
        key=target.relative_to(dst).as_posix()
        if key not in seen:
            transfer(source,target);seen.add(key)

    def sync_files():
        for pic in src.glob('*.png'):
            copy_case_file(pic,dst/pic.name)
        rejected=src/'failed-cases'
        if rejected.is_dir():
            target=dst/'failed-cases';target.mkdir(exist_ok=True)
            for pattern in ('*.png','*.json'):
                for diagnostic in rejected.glob(pattern):
                    copy_case_file(diagnostic,target/diagnostic.name)
        for key in ('rows.json','daybar.txt','progress.txt','failed.txt'):
            fp=src/key
            if fp.is_file():
                data=fp.read_bytes()
                if not (dst/key).exists() or (dst/key).read_bytes()!=data:
                    temp=dst/(key+'.part');temp.write_bytes(data);temp.replace(dst/key)

    while True:
        sync_files()
        info=(dst/'progress.txt').read_text() if (dst/'progress.txt').exists() else ''
        accepted=sum('/' not in key and key.endswith('.png') for key in seen)
        rejected=sum(key.startswith('failed-cases/') and key.endswith('.json') for key in seen)
        status=(accepted,rejected,info)
        if status!=previous:
            previous=status;last=time.monotonic()
            print(f'[{time.strftime("%H:%M:%S")}] {dst.name}: {accepted} accepted PNG; {rejected} rejected cases; {info}',flush=True)
        if (src/'failed.txt').is_file() or (dst/'failed.txt').exists():
            # A terminal failure may be published after the first glob. All
            # rejected images, exact errors, and final successful subset must
            # be copied before the partial artifact is uploaded by CI.
            sync_files()
            raise SystemExit('Native renderer: '+(dst/'failed.txt').read_text())
        if (src/'done.txt').is_file():
            # The producer atomically publishes final rows before done. Copy
            # any late successful PNG, but a rejected-case directory or failed
            # marker can NEVER coexist with a successful completion.
            sync_files()
            if ((src/'failed-cases').exists() or (dst/'failed-cases').exists() or
                    (src/'failed.txt').exists() or (dst/'failed.txt').exists()):
                raise SystemExit('Native completion contains rejected cases')
            if (src/'done.txt').read_text().strip()!='ok':
                raise SystemExit('Invalid native completion marker')
            receipt=(src/'rows.json').read_bytes()
            for row in json.loads(receipt):
                name=row['png']
                if Path(name).name!=name or not name.endswith('.png') or not (src/name).is_file():
                    raise SystemExit('Native completion lists a missing/invalid PNG: '+name)
                copy_case_file(src/name,dst/name)
            final_rows=dst/'rows.json.part';final_rows.write_bytes(receipt);final_rows.replace(dst/'rows.json')
            done=dst/'done.txt.part';done.write_bytes((src/'done.txt').read_bytes());done.replace(dst/'done.txt')
            return
        if time.monotonic()-start>timeout or time.monotonic()-last>idle:
            sync_files()
            raise SystemExit(f'Native renderer timed out: {accepted} accepted PNG; {rejected} rejected cases; '+info)
        time.sleep(2)


def preview(folder,revision):
    from PIL import Image
    from cases_v2 import KINDS,manifest
    from verify import has_visible_content,native_layout_proof,boundary_proof,require_completed_apple_phase
    require_completed_apple_phase(folder)
    expected=[k+'-medium-dark' for k in KINDS]
    plan={c['id']:c for c in manifest(folder.name)}
    rows=json.loads((folder/'rows.json').read_text()); found={r['id']:r for r in rows}
    if set(expected)!=set(found) or len(rows)!=len(expected):
        raise SystemExit('Incomplete real 7-widget showcase')
    captures=[]
    for name in expected:
        p=plan[name];r=found[name];fp=folder/(name+'.png')
        if (p['case']!='showcase' or r['kind']!=p['kind'] or r['family']!='medium' or
            r['renderer']!='SwiftUI-ImageRenderer' or r['locked'] or r['png']!=fp.name):
            raise SystemExit('Wrong source '+name)
        with Image.open(fp) as image:
            if image.format!='PNG' or image.size!=(2*p['width'],2*p['height']) or not has_visible_content(image):
                raise SystemExit('Invalid or blank '+name)
            digest=hashlib.sha256(fp.read_bytes()).hexdigest()
            captures.append(dict(id=name,kind=r['kind'],family=r['family'],fixture=p['case'],pixels=image.size,sha256=digest,renderer=r['renderer']))
            captures[-1].update(boundary_proof(p,r))
            captures[-1].update(native_layout_proof(p,r))
    if len({c['sha256'] for c in captures})!=7:
        raise SystemExit('Distinct seven widgets rendered identically')
    (folder/'manifest.json').write_text(json.dumps(dict(sha=revision,captureType='SwiftUI-ImageRenderer',
        verifiedScope='seven-medium-showcase-only',fullMatrixVerified=False,device=(folder/'device.txt').read_text(),captures=captures),ensure_ascii=False))
    print(folder.name,'7/7 verified native showcase only; full suite is separate',flush=True)


if __name__=='__main__':
    args=sys.argv[1:]
    if args[0]=='bounded':sys.exit(bounded(int(args[1]),args[2:]))
    if args[0]=='session':
        print(session_container(json.loads(Path(args[1]).read_text()), args[2], args[3], Path(args[4]).read_text()))
    elif args[0]=='watch':sync_progress(Path(args[1]),Path(args[2]),int(args[3]),int(args[4]))
    elif args[0]=='preview':preview(Path(args[1]),args[2])
    else:raise SystemExit('Unknown supervision action')
