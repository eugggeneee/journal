"""One actual native simulator per profile. Generate stable app-only output paths."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
from app_capture import DIRS,identity,seal

TOOL=Path(__file__).resolve().parent

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--app",type=Path,required=True)
    p.add_argument("--output",type=Path,required=True)
    p.add_argument("--work",type=Path,required=True)
    p.add_argument("--profile",choices=("portrait","iphone","ipad"),required=True)
    p.add_argument("--smoke",action="store_true")
    args=p.parse_args()
    timer=time.monotonic()
    env={**os.environ,"JOURNAL_APP_SMOKE":"true" if args.smoke else "false"}
    command=[sys.executable,str(TOOL/"record.py"),str(args.app),str(args.work)]
    if args.profile!="portrait":
        command.extend(["--profile",args.profile])
    subprocess.run(command,env=env,check=True)
    raw=args.work
    if args.profile=="portrait" and not args.smoke:
        folder=raw/"fonts"
        folder.mkdir(exist_ok=True)
        for face in ("Black","Bold","Medium"):
            shutil.copyfile(Path(os.environ["FLUTTER_ROOT"])/f"bin/cache/artifacts/material_fonts/Roboto-{face}.ttf",folder/f"roboto-{face.lower()}.ttf")
    if args.profile!="portrait":
        raw=raw/"landscape"/args.profile
    ident=identity(os.environ["TAG"],os.environ["SOURCE_SHA"],os.environ["RECIPE_SHA"],os.environ["RELEASE_KEY"],args.profile,args.smoke)
    seal(raw,args.output/DIRS[args.profile],args.app,ident)
    print(f"Native iOS capture, verification and staging: {time.monotonic()-timer:.2f} seconds",flush=True)

if __name__=="__main__": main()
