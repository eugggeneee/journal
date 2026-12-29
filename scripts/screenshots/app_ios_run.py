"""A single iPhone build/boot for portrait + landscape, with separable validated checkpoints."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
from app_capture import DIRS,identity,seal

TOOL=Path(__file__).resolve().parent


def capture(args):
    started=time.monotonic()
    from app_supplement_identity import shard
    if shard() is not None and (args.profile != 'portrait' or args.smoke):
        raise ValueError('Isolated supplement captures portrait only')
    wanted=("portrait","iphone") if args.profile=="phone" else (args.profile,)
    todo=[p for p in wanted if not (args.output/DIRS[p]/"capture.json").is_file()]
    raw={}
    receipt=args.work.parent/"ios-session-receipt.json"
    os.environ["JOURNAL_APP_DEVICE_RECEIPT"]=str(receipt.resolve())
    if args.smoke and todo:
        harness=args.app/"integration_test/journal_screens_test.dart"
        selector="const bool.fromEnvironment('JOURNAL_APP_SMOKE')"
        text=harness.read_text()
        if text.count(selector)!=1 or todo!=["portrait"]:
            raise ValueError("Unexpected smoke profile or fixture")
        harness.write_text(text.replace(selector,"true"))
    if todo==["portrait","iphone"]:
        # Same compiled integration suite and actual UDID throughout. Do not remove the 20 palette home variants.
        from palette_capture import fixture,capture as run_joint
        fixture(args.app,["default"],True,keep_home_variants=True)
        run_joint(args.app,args.work,["default"],"iphone",True)
        phone=args.work/"default"
        wide=args.work/"wide"
        (phone/"landscape").rename(wide)
        raw={"portrait":phone,"iphone":wide/"iphone"}
    else:
        for profile in todo:
            work=args.work/profile
            # Only the reviewed released beta's Intel portrait smoke needs
            # the cold-host recovery. The ordinary recorder stays unchanged.
            from app_ios_intel_smoke import selected
            recorder = "app_ios_intel_smoke.py" if selected(args.smoke, profile) else "record.py"
            command=[sys.executable,str(TOOL/recorder),str(args.app),str(work)]
            if profile!="portrait":
                command.extend(["--profile",profile])
            subprocess.run(command,check=True)
            raw[profile]=work if profile=="portrait" else work/"landscape"/profile
    for profile,path in raw.items():
        shutil.copyfile(receipt,path/"proof.json")
        if profile=="portrait" and not args.smoke:
            folder=path/"fonts"
            folder.mkdir(exist_ok=True)
            for face in ("Black","Bold","Medium"):
                shutil.copyfile(Path(os.environ["FLUTTER_ROOT"])/f"bin/cache/artifacts/material_fonts/Roboto-{face}.ttf",folder/f"roboto-{face.lower()}.ttf")
        ident=identity(os.environ["TAG"],os.environ["SOURCE_SHA"],os.environ["RECIPE_SHA"],os.environ["RELEASE_KEY"],profile,args.smoke)
        seal(path,args.output/DIRS[profile],args.app,ident)
    print(f"Native iOS run: {todo}; {time.monotonic()-started:.2f} seconds including setup, native capture and validation",flush=True)


def main():
    p=argparse.ArgumentParser()
    p.add_argument("--app",type=Path,required=True)
    p.add_argument("--output",type=Path,required=True)
    p.add_argument("--work",type=Path,required=True)
    p.add_argument("--profile",choices=("phone","portrait","iphone","ipad"),required=True)
    p.add_argument("--smoke",action="store_true")
    capture(p.parse_args())
if __name__=="__main__": main()
