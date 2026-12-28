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
from app_capture import digest
from app_prepare import capture_artwork_variant


def observe(udid,app):
    output=os.environ.get("JOURNAL_APP_DEVICE_RECEIPT","")
    if not output:
        return
    receipt=Path(output)
    if receipt.is_file():
        return
    if not re.fullmatch(r"[a-fA-F0-9-]{36}",udid):
        raise ValueError("Invalid simulator UDID")
    inventory=json.loads(subprocess.check_output(["xcrun","simctl","list","devices","--json"]))
    options=[(runtime,d) for runtime,devs in inventory["devices"].items() for d in devs if d.get("udid")==udid and d.get("state")=="Booted"]
    if len(options)!=1:
        raise ValueError("No matching live booted simulator")
    runtime,device=options[0]
    types=json.loads(subprocess.check_output(["xcrun","simctl","list","devicetypes","--json"]))["devicetypes"]
    typ=next(t["name"] for t in types if t["identifier"]==device["deviceTypeIdentifier"])
    bundle="eugggeneee.journal"
    path=Path(subprocess.check_output(["xcrun","simctl","get_app_container",udid,bundle,"app"],text=True).strip())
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
          "deviceType":device["deviceTypeIdentifier"],"model":typ,"bundleID":bundle,"nativeVersion":info.get("CFBundleVersion"),
          "tag":os.environ["TAG"],"sourceSHA":os.environ["SOURCE_SHA"],"recipeSHA":os.environ["RECIPE_SHA"],
          "sourceLockSHA256":subprocess.check_output(["git","show","HEAD:pubspec.lock"],cwd=app),
          "fixtureSHA256":digest(app/"integration_test/journal_screens_test.dart"),
          "installedSHA256":{f.relative_to(path).as_posix():digest(f) for f in files}}
    variant = capture_artwork_variant(app)
    if variant is not None:
        data["artworkVariant"] = variant
    from app_supplement_identity import proof_fields
    data.update(proof_fields(app))
    from hashlib import sha256
    data["sourceLockSHA256"]=sha256(data["sourceLockSHA256"]).hexdigest()
    receipt.write_text(json.dumps(data,sort_keys=True,indent=2)+"\n")
