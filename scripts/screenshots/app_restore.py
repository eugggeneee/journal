"""Optionally resume a previously completed *native shard*, never a different release or smoke."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from app_capture import DIRS,identity,verify,walk


def restore(run,profile,app,out,smoke):
    if not run:
        return False
    if not re.fullmatch(r"[1-9][0-9]{0,18}",run):
        raise ValueError("Invalid run ID")
    repo=os.environ["GITHUB_REPOSITORY"]
    event=json.loads(subprocess.check_output(["gh","api",f"repos/{repo}/actions/runs/{run}"]))
    if (event["head_repository"]["full_name"]!=repo or event["path"]!=".github/workflows/screenshots.yml"
        or event["event"] not in ("workflow_dispatch","release") or event["head_sha"]!=os.environ["RECIPE_SHA"]):
        raise ValueError("Can only resume a trusted same-recipe gallery run; PR artifacts are never used")
    ident=identity(os.environ["TAG"],os.environ["SOURCE_SHA"],os.environ["RECIPE_SHA"],os.environ["RELEASE_KEY"],profile,smoke)
    name="app-android" if profile=="android" else f"app-ios-{profile}"
    pages=json.loads(subprocess.check_output(["gh","api","--paginate","--slurp",f"repos/{repo}/actions/runs/{run}/artifacts?per_page=100"]))
    artifacts=[a for page in pages for a in page["artifacts"] if a["name"]==name and not a["expired"]]
    if not artifacts:
        print(f"No usable {name} checkpoint; taking a fresh native capture.")
        return False
    if len(artifacts)!=1:
        raise ValueError("Ambiguous checkpoint")
    with tempfile.TemporaryDirectory() as temp:
        dest=Path(temp)
        subprocess.run(["gh","run","download",run,"--repo",repo,"--name",name,"-D",str(dest)],check=True)
        allowed=DIRS[profile]
        if any(not x.startswith(allowed+"/") for x in walk(dest)):
            raise ValueError("Unexpected checkpoint paths")
        verify(dest/allowed,app,ident)
        (out/allowed).parent.mkdir(parents=True,exist_ok=True)
        shutil.copytree(dest/allowed,out/allowed)
    return True


if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("--run",default="")
    p.add_argument("--profile",choices=(*DIRS,"phone"),required=True)
    p.add_argument("--app",type=Path,required=True)
    p.add_argument("--out",type=Path,required=True)
    p.add_argument("--smoke",action="store_true")
    args=p.parse_args()
    profiles=("portrait","iphone") if args.profile=="phone" else (args.profile,)
    results=[restore(args.run,profile,args.app,args.out,args.smoke) for profile in profiles]
    ok=all(results)
    with open(os.environ["GITHUB_OUTPUT"],"a") as out:
        print(f"ready={'true' if ok else 'false'}",file=out)
