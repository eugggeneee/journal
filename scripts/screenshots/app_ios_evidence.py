"""Bind the real simulator/install to the settled Flutter callback on the same UDID.

This attests to an installed instrumented app, not an App Store executable or a physical phone.
Writes only inside the disposable app-only worker, once per device.
"""
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
import time
from app_capture import digest
from app_prepare import capture_artwork_variant


def _device_identity(udid, query):
    if not re.fullmatch(r"[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}",udid):
        raise ValueError("Invalid simulator UDID")
    inventory=json.loads(query(["xcrun","simctl","list","devices","--json"]))
    options=[(runtime,d) for runtime,devs in inventory["devices"].items() for d in devs if d.get("udid")==udid and d.get("state")=="Booted"]
    if len(options)!=1:
        raise ValueError("No matching live booted simulator")
    runtime,device=options[0]
    types=json.loads(query(["xcrun","simctl","list","devicetypes","--json"]))["devicetypes"]
    models=[t["name"] for t in types if t["identifier"]==device["deviceTypeIdentifier"]]
    if len(models)!=1:
        raise ValueError("Missing or ambiguous simulator device type")
    return udid,runtime,device["deviceTypeIdentifier"],models[0]


def _query_before(deadline):
    def query(command, **kwargs):
        remaining=deadline-time.monotonic()
        if remaining<=0:
            raise subprocess.TimeoutExpired(command,0)
        return subprocess.check_output(command,timeout=remaining,**kwargs)
    return query


MOTION_METHOD = "simctl app container after native tour startup; sealed at matching settled callback"


class InstallObservationTrace:
    """Bounded in-memory wall-clock stages; only failed handshakes expose them.

    This contains no install path, contents, hashes, or alternate authority.
    It measures the existing synchronous work, outside all motion timings.
    """
    def __init__(self,pid):
        self.pid=pid
        self.started=time.monotonic()
        self.deadline=self.started+35
        self.stages=[]

    def step(self,name,operation):
        started=time.monotonic()
        row=dict(stage=name,startedSeconds=round(started-self.started,6))
        try:
            result=operation()
            row['status']='returned'
            return result
        except Exception as error:
            row.update(status='failed',error=type(error).__name__)
            raise
        finally:
            row['durationSeconds']=round(time.monotonic()-started,6)
            self.stages.append(row)

    def failure(self,error):
        return dict(livePID=self.pid, deadlineSeconds=35,
                    elapsedSeconds=round(time.monotonic()-self.started,6),
                    error=type(error).__name__,stages=list(self.stages))


class MotionInstallObserver:
    """One fresh installed-app query before measured work; seal on real callback."""
    def __init__(self, udid, app, identity):
        self.udid, self.app, self.identity = udid, app, identity
        output=os.environ.get("JOURNAL_APP_DEVICE_RECEIPT","")
        if not output:
            raise ValueError("Missing motion device receipt destination")
        self.receipt=Path(output)
        self.pid=None
        self.data=None
        self.sealed=False
        self.failed=False
        self._failure_diagnostic=None

    @property
    def started(self):
        return self.pid is not None or self.failed

    def failure_diagnostic(self):
        return self._failure_diagnostic

    def begin(self, pid):
        # The actual running instrumentation emits this once, after Flutter
        # installs/launches it. Nothing is cached from the earlier launch app.
        if self.started or type(pid) is not int or pid<=0 or self.receipt.exists():
            self.failed=True
            raise ValueError("Duplicate, invalid or stale native install handshake")
        self.pid=pid  # Real activity even if the authoritative query fails.
        trace=InstallObservationTrace(pid)
        try:
            self.data=_collect(self.udid,self.app,self.identity,trace.deadline,trace=trace)
            self.data.update(method=MOTION_METHOD,livePID=pid)
        except Exception as error:
            self.failed=True
            self._failure_diagnostic=trace.failure(error)
            raise

    def __call__(self, pid):
        if self.failed or self.data is None or type(pid) is not int or pid!=self.pid:
            self.failed=True
            raise ValueError("Missing or mismatched live native install handshake")
        if self.sealed:
            if not self.receipt.is_file():
                self.failed=True
                raise ValueError("Sealed native install receipt disappeared")
            return
        try:
            self.receipt.parent.mkdir(parents=True,exist_ok=True)
            # Same-directory atomic creation; never replace a stale receipt.
            tmp=None
            try:
                with tempfile.NamedTemporaryFile(mode="w",encoding="utf-8",dir=self.receipt.parent,
                                                 prefix=".install-receipt-",delete=False) as file:
                    tmp=Path(file.name)
                    file.write(json.dumps(self.data,sort_keys=True,indent=2)+"\n")
                os.link(tmp,self.receipt)
            finally:
                if tmp is not None:
                    tmp.unlink(missing_ok=True)
            self.sealed=True
        except Exception:
            self.failed=True
            raise


def motion_observer(udid,app):
    # Inventory is slow on a busy CoreSimulator. Read it before the tour;
    # the installed-app query is only allowed once native test startup speaks.
    identity=_device_identity(udid,_query_before(time.monotonic()+45))
    return MotionInstallObserver(udid,app,identity)


def observe(udid,app):
    _observe(udid,app,None,None)


def _observe(udid,app,identity,deadline):
    output=os.environ.get("JOURNAL_APP_DEVICE_RECEIPT","")
    if not output:
        return
    receipt=Path(output)
    if receipt.is_file():
        return
    data=_collect(udid,app,identity,deadline)
    receipt.parent.mkdir(parents=True,exist_ok=True)
    receipt.write_text(json.dumps(data,sort_keys=True,indent=2)+"\n")


def _collect(udid,app,identity,deadline,*,trace=None):
    query=subprocess.check_output if deadline is None else _query_before(deadline)
    step=trace.step if trace is not None else lambda _name,operation:operation()
    observed_id,runtime,device_type,model=identity or _device_identity(udid,query)
    if observed_id!=udid:
        raise ValueError("Device changed before install observation")
    bundle="eugggeneee.journal"
    path=Path(step('get-app-container',lambda:query(
        ["xcrun","simctl","get_app_container",udid,bundle,"app"],text=True)).strip())
    if not path.is_absolute() or path.suffix!=".app":
        raise ValueError("Expected an installed simulator app bundle")
    info=step('installed-info-read',lambda:plistlib.loads((path/"Info.plist").read_bytes()))
    executable=info["CFBundleExecutable"]
    if info.get("CFBundleIdentifier")!=bundle or not re.fullmatch(r"[A-Za-z0-9_-]+",executable):
        raise ValueError("Unexpected installed application identity")
    def installed_files():
        files=[('installed-info-hash',path/"Info.plist"),('installed-executable-hash',path/executable)]
        for label,rel in (('installed-framework-hash',"Frameworks/App.framework/App"),
                          ('installed-kernel-hash',"Frameworks/App.framework/flutter_assets/kernel_blob.bin")):
            candidate=path/rel
            if candidate.is_file():
                files.append((label,candidate))
        if len(files)<3:
            raise ValueError("Missing installed Flutter application")
        return files
    files=step('installed-file-inventory',installed_files)
    data={"method":"simctl io after settled app test callback","udid":udid,"runtime":runtime,
          "deviceType":device_type,"model":model,"bundleID":bundle,"nativeVersion":info.get("CFBundleVersion"),
          "tag":os.environ["TAG"],"sourceSHA":os.environ["SOURCE_SHA"],"recipeSHA":os.environ["RECIPE_SHA"],
          "sourceLockSHA256":step('source-lock-git',lambda:query(["git","show","HEAD:pubspec.lock"],cwd=app)),
          "fixtureSHA256":step('fixture-hash',lambda:digest(app/"integration_test/journal_screens_test.dart")),
          "installedSHA256":{f.relative_to(path).as_posix():step(label,lambda:digest(f)) for label,f in files}}
    variant = step('artwork-variant',lambda:capture_artwork_variant(app))
    if variant is not None:
        data["artworkVariant"] = variant
    from app_supplement_identity import proof_fields
    data.update(step('supplement-proof',lambda:proof_fields(app)))
    from hashlib import sha256
    data["sourceLockSHA256"]=step('source-lock-hash',lambda:sha256(data["sourceLockSHA256"]).hexdigest())
    def verify_deadline():
        if deadline is not None and time.monotonic()>=deadline:
            raise TimeoutError("Installed bundle observation exceeded native lookup budget")
    step('verify-deadline',verify_deadline)
    if trace is not None:verify_deadline()
    return data
