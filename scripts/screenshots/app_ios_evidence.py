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


def motion_observer(udid,app):
    # Inventory is slow on a busy CoreSimulator. Read it before the tour;
    # only query the *installed app* on this exact device once its Dart test calls back.
    identity=_device_identity(udid,_query_before(time.monotonic()+45))
    def live_install():
        # One shared budget for all subsequent subprocesses, not 35s per query.
        # Leave time to return the actual failure within the Dart 60s request.
        _observe(udid,app,identity,time.monotonic()+35)
    return live_install


def observe(udid,app):
    _observe(udid,app,None,None)


def _observe(udid,app,identity,deadline):
    output=os.environ.get("JOURNAL_APP_DEVICE_RECEIPT","")
    if not output:
        return
    receipt=Path(output)
    if receipt.is_file():
        return
    query=subprocess.check_output if deadline is None else _query_before(deadline)
    observed_id,runtime,device_type,model=identity or _device_identity(udid,query)
    if observed_id!=udid:
        raise ValueError("Device changed before install observation")
    bundle="eugggeneee.journal"
    path=Path(query(["xcrun","simctl","get_app_container",udid,bundle,"app"],text=True).strip())
    if not path.is_absolute() or path.suffix!=".app":
        raise ValueError("Expected an installed simulator app bundle")
    info=plistlib.loads((path/"Info.plist").read_bytes())
    executable=info["CFBundleExecutable"]
    if info.get("CFBundleIdentifier")!=bundle or not re.fullmatch(r"[A-Za-z0-9_-]+",executable):
        raise ValueError("Unexpected installed application identity")
    files=[path/"Info.plist",path/executable]
    for rel in ("Frameworks/App.framework/App","Frameworks/App.framework/flutter_assets/kernel_blob.bin"):
        candidate=path/rel
        if candidate.is_file():
            files.append(candidate)
    if len(files)<3:
        raise ValueError("Missing installed Flutter application")
    receipt.parent.mkdir(parents=True,exist_ok=True)
    data={"method":"simctl io after settled app test callback","udid":udid,"runtime":runtime,
          "deviceType":device_type,"model":model,"bundleID":bundle,"nativeVersion":info.get("CFBundleVersion"),
          "tag":os.environ["TAG"],"sourceSHA":os.environ["SOURCE_SHA"],"recipeSHA":os.environ["RECIPE_SHA"],
          "sourceLockSHA256":query(["git","show","HEAD:pubspec.lock"],cwd=app),
          "fixtureSHA256":digest(app/"integration_test/journal_screens_test.dart"),
          "installedSHA256":{f.relative_to(path).as_posix():digest(f) for f in files}}
    variant = capture_artwork_variant(app)
    if variant is not None:
        data["artworkVariant"] = variant
    from app_supplement_identity import proof_fields
    data.update(proof_fields(app))
    from hashlib import sha256
    data["sourceLockSHA256"]=sha256(data["sourceLockSHA256"]).hexdigest()
    if deadline is not None and time.monotonic()>=deadline:
        raise TimeoutError("Installed bundle observation exceeded callback budget")
    receipt.write_text(json.dumps(data,sort_keys=True,indent=2)+"\n")
