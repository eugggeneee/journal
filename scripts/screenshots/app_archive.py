"""Atomic publication of a complete app-only archive plus the legacy per-channel gallery."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import time
from latest import latest
from app_capture import complete, identity
from app_release import identify
from pack import validate_publication


def git(*args,cwd=None,check=True):
    return subprocess.run(["git",*args],cwd=cwd,check=check,stdout=subprocess.PIPE,text=True).stdout.strip()


def tree(repo, ref, path):
    return git("rev-parse","--verify",f"{ref}:{path}",cwd=repo,check=False)


def plan():
    return dict(tag=os.environ["TAG"],source=os.environ["SOURCE_SHA"],recipe=os.environ["RECIPE_SHA"],
                key=os.environ["RELEASE_KEY"],channel=os.environ["GALLERY_CHANNEL"])


def archived(repo,ref,env):
    p=f"app-screens/releases/{env['tag']}/{env['key']}"
    raw=git("show",f"{ref}:app-screens/index/{env['key']}.json",cwd=repo,check=False)
    if not raw:
        return False
    data=json.loads(raw)
    return (data.get("release")==env and len(data.get("tree",""))==40 and
            data["tree"]==tree(repo,ref,p) and bool(tree(repo,ref,p+"/ios")) and bool(tree(repo,ref,p+"/android")))


def publish(originals,pack,app,repo):
    env=plan()
    tag,source,recipe,key,channel=map(env.get,("tag","source","recipe","key","channel"))
    ident=identity(tag,source,recipe,key,"portrait",False)
    profiles=["portrait","android"]+(["iphone","ipad"] if os.environ["LANDSCAPE"]=="true" else [])
    complete(originals,app,ident,profiles)
    ids=json.loads((app/"assets/icons/icons.json").read_text())
    os.environ["CHANNEL"]=channel
    if not validate_publication(pack,tag,ids,source):
        raise ValueError("Invalid legacy public gallery")
    # A release can't be retagged or have signed binaries replaced between plan and publication.
    meta=identify(channel,tag,source)
    import hashlib
    if hashlib.sha256(json.dumps({**meta,"recipe":recipe},sort_keys=True).encode()).hexdigest()!=key:
        raise ValueError("Release changed during capture")
    archive=f"app-screens/releases/{tag}/{key}"
    host=f"https://github.com/{os.environ['GITHUB_REPOSITORY']}.git"
    git("init","-q","-b","screenshots",str(repo))
    git("remote","add","origin",host,cwd=repo)
    # Do not download all previous large PNGs to update a two-file pointer.
    git("sparse-checkout","init","--no-cone",cwd=repo)
    paths=[f"/{archive}/",f"/app-screens/index/{key}.json",f"/app-screens/channels/{channel}.json","/pack/README.md",f"/pack/{channel}/"]
    git("sparse-checkout","set","--no-cone",*paths,cwd=repo)
    if "GALLERY_TEST_REMOTE" in os.environ:
        raise ValueError("No configurable write destination")
    for attempt in range(3):
        git("fetch","--depth=1","--filter=blob:none","origin","refs/heads/screenshots",cwd=repo)
        git("reset","--hard","FETCH_HEAD",cwd=repo)
        durable=repo/archive
        exists=bool(tree(repo,"HEAD",archive))
        if exists and not archived(repo,"HEAD",env):
            raise ValueError("Existing immutable archive does not match the recorded tree")
        if not exists:
            shutil.copytree(originals,durable)
            git("add","--",archive,cwd=repo)
        intact=git("write-tree",cwd=repo)
        archive_tree=tree(repo,intact,archive)
        payload={"release":env,"tree":archive_tree}
        def put(path,data):
            dest=repo/path
            dest.parent.mkdir(parents=True,exist_ok=True)
            dest.write_text(json.dumps(data,sort_keys=True,indent=2)+"\n")
        put(f"app-screens/index/{key}.json",payload)
        latest_tag=latest(channel)
        if latest_tag==tag:
            dest=repo/f"pack/{channel}"
            # Preserve the last successful gallery unless BOTH extracted packs passed validation.
            if dest.exists():
                shutil.rmtree(dest)
            shutil.copytree(pack,dest)
            put(f"app-screens/channels/{channel}.json",{**payload,"path":archive})
        git("add","--","app-screens",f"pack/{channel}",cwd=repo) if latest_tag==tag else git("add","--","app-screens",cwd=repo)
        if not git("diff","--cached","--name-only",cwd=repo):
            return
        git("-c","user.name=github-actions[bot]","-c","user.email=41898282+github-actions[bot]@users.noreply.github.com",
            "commit","-qm",f"docs(gallery): проверенные экраны {tag}",cwd=repo)
        if latest_tag==tag and latest(channel)!=tag:
            continue
        result=subprocess.run(["git","push","origin","HEAD:refs/heads/screenshots"],cwd=repo)
        if result.returncode==0:
            with open(os.environ["GITHUB_STEP_SUMMARY"],"a") as summary:
                print(f"[Исходные кадры {tag}]({host.removesuffix('.git')}/tree/screenshots/{archive})",file=summary)
            return
        time.sleep(2**attempt)
    raise RuntimeError("Publication changed concurrently; no force push allowed")


if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("verb",choices=("ready","publish"))
    p.add_argument("paths",type=Path,nargs="+")
    a=p.parse_args()
    if a.verb=="ready":
        print("true" if archived(a.paths[0],"FETCH_HEAD",plan()) else "false")
    else:
        publish(*a.paths)
