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
from app_release import identify, api, SHA, release_key, recipe_digest
from pack import validate_publication


def git(*args,cwd=None,check=True):
    return subprocess.run(["git",*args],cwd=cwd,check=check,stdout=subprocess.PIPE,stderr=None if check else subprocess.PIPE,text=True).stdout.strip()


def tree(repo, ref, path):
    return git("rev-parse","--verify",f"{ref}:{path}",cwd=repo,check=False)


def plan():
    return dict(tag=os.environ["TAG"],source=os.environ["SOURCE_SHA"],recipe=os.environ["RECIPE_SHA"],
                key=os.environ["RELEASE_KEY"],channel=os.environ["GALLERY_CHANNEL"],
                digest=os.environ["RECIPE_DIGEST"],runner=os.environ["CAPTURE_RUNNER"])


def same_inputs(old,new):
    return isinstance(old,dict) and set(old)==set(new) and all(old.get(k)==v for k,v in new.items() if k!="recipe")


def archived(repo,ref,env):
    p=f"app-screens/releases/{env['tag']}/{env['key']}"
    raw=git("show",f"{ref}:app-screens/index/{env['key']}.json",cwd=repo,check=False)
    if not raw:
        return False
    data=json.loads(raw)
    return (same_inputs(data.get("release"),env) and len(data.get("tree",""))==40 and
            data["tree"]==tree(repo,ref,p) and bool(tree(repo,ref,p+"/ios")) and bool(tree(repo,ref,p+"/android")))


def active_matches(repo,ref,env):
    raw=git("show",f"{ref}:app-screens/channels/{env['channel']}.json",cwd=repo,check=False)
    if not raw:
        return False
    active=json.loads(raw)
    pack_tree=tree(repo,ref,f"pack/{env['channel']}")
    return same_inputs(active.get("release"),env) and len(pack_tree)==40 and active.get("galleryTree")==pack_tree


def may_promote(repo,ref,env,meta=None,compare=api):
    raw=git("show",f"{ref}:app-screens/channels/{env['channel']}.json",cwd=repo,check=False)
    if not raw:
        return True
    head=json.loads(raw)
    prior=head["release"]
    if prior["tag"]!=env["tag"]:
        return True
    if prior["source"]!=env["source"] or (meta is not None and head.get("published")!=meta):
        raise ValueError("A published tag or its assets changed; refusing to replace the known release")
    if prior["recipe"]==env["recipe"]:
        return True
    if not SHA.fullmatch(prior["recipe"]) or not SHA.fullmatch(env["recipe"]):
        raise ValueError("Unknown recipe ancestry")
    result=compare(f"compare/{prior['recipe']}...{env['recipe']}")["status"]
    return result=="ahead"  # Never backdate a gallery just because the release tag is still latest.


def publish(originals,pack,app,repo,android):
    env=plan()
    tag,source,recipe,key,channel=map(env.get,("tag","source","recipe","key","channel"))
    ident=identity(tag,source,recipe,key,"portrait",False)
    profiles=["portrait","android"]+(["iphone","ipad","pixel","tablet"] if os.environ["LANDSCAPE"]=="true" else [])
    complete(originals,app,ident,profiles)
    ids=json.loads((app/"assets/icons/icons.json").read_text())
    os.environ["CHANNEL"]=channel
    if not validate_publication(pack,tag,ids,source):
        raise ValueError("Invalid legacy public gallery")
    from android_gallery import validate
    validate(android,app,tag,source,channel,"tablet" in profiles,originals)
    # A release can't be retagged or have signed binaries replaced between plan and publication.
    meta=identify(channel,tag,source)
    if recipe_digest(Path.cwd(),recipe)!=env["digest"] or release_key(meta,env["digest"],env["runner"])!=key:
        raise ValueError("Release changed during capture")
    archive=f"app-screens/releases/{tag}/{key}"
    host=f"https://github.com/{os.environ['GITHUB_REPOSITORY']}.git"
    git("init","-q","-b","screenshots",str(repo))
    git("remote","add","origin",host,cwd=repo)
    # Do not download all previous large PNGs to update a two-file pointer.
    git("sparse-checkout","init","--no-cone",cwd=repo)
    paths=[f"/{archive}/",f"/app-screens/index/{key}.json",f"/app-screens/channels/{channel}.json","/pack/README.md",f"/pack/{channel}/"]
    git("sparse-checkout","set","--no-cone",*paths,cwd=repo)
    for attempt in range(3):
        git("fetch","--depth=1","--filter=blob:none","origin","refs/heads/screenshots",cwd=repo)
        git("reset","--hard","FETCH_HEAD",cwd=repo)
        durable=repo/archive
        exists=bool(tree(repo,"HEAD",archive))
        if exists and not archived(repo,"HEAD",env):
            raise ValueError("Existing immutable archive does not match the recorded tree")
        if exists:
            for profile in profiles:
                from app_capture import DIRS
                rel=DIRS[profile]+"/capture.json"
                previous=json.loads(git("show",f"HEAD:{archive}/{rel}",cwd=repo))
                current=json.loads((originals/rel).read_text())
                native=lambda rec: {k:v for k,v in rec["files"].items() if k.endswith(".png")}
                if native(previous)!=native(current):
                    raise ValueError("Recapture conflicts with immutable originals; keep previous gallery")
            if latest(channel)!=tag or active_matches(repo,"HEAD",env) or not may_promote(repo,"HEAD",env,meta):
                return  # same original/native key: keep original pack (including rebuiltAt) and pointer
        if not exists:
            shutil.copytree(originals,durable)
            git("add","--",archive,cwd=repo)
        intact=git("write-tree",cwd=repo)
        archive_tree=tree(repo,intact,archive)
        payload={"release":env,"tree":archive_tree,"published":meta}
        def put(path,data):
            dest=repo/path
            dest.parent.mkdir(parents=True,exist_ok=True)
            dest.write_text(json.dumps(data,sort_keys=True,indent=2)+"\n")
        put(f"app-screens/index/{key}.json",payload)
        latest_tag=latest(channel)
        promote=latest_tag==tag and may_promote(repo,"HEAD",env,meta)
        if promote:
            dest=repo/f"pack/{channel}"
            # Preserve the last successful gallery unless BOTH extracted packs passed validation.
            if dest.exists():
                shutil.rmtree(dest)
            shutil.copytree(pack,dest)
            shutil.copytree(android,dest/"android")
            info=["# Галереи Journal", ""]
            for label in ("stable","beta"):
                if label==channel:
                    release=tag
                else:
                    other=git("show",f"HEAD:pack/{label}/manifest.json",cwd=repo,check=False)
                    release=json.loads(other)["tag"] if other else None
                if release:
                    info.append(f"[{label} · {release}]({label}/)")
                    if (label==channel or tree(repo,"HEAD",f"pack/{label}/android/manifest.json")):
                        info.append(f"[Android · {release}]({label}/android/)")
            (repo/"pack/README.md").write_text("\n".join(info)+"\n")
            git("add","--",f"pack/{channel}",cwd=repo)
            gallery_tree=tree(repo,git("write-tree",cwd=repo),f"pack/{channel}")
            put(f"app-screens/channels/{channel}.json",{**payload,"path":archive,"galleryTree":gallery_tree})
        git("add","--","app-screens","pack/README.md",f"pack/{channel}",cwd=repo) if promote else git("add","--","app-screens",cwd=repo)
        if not git("diff","--cached","--name-only",cwd=repo):
            return
        git("-c","user.name=github-actions[bot]","-c","user.email=41898282+github-actions[bot]@users.noreply.github.com",
            "commit","-qm",f"docs(gallery): проверенные экраны {tag}",cwd=repo)
        if promote and latest(channel)!=tag:
            continue
        # Staging hundreds of native PNGs may take time. Revalidate release ID,
        # exact tag binding and both APK/IPA asset digests immediately before EVERY push.
        now=identify(channel,tag,source)
        if now!=meta or release_key(now,env["digest"],env["runner"])!=key:
            raise ValueError("Published tag or assets changed before push; no gallery written")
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
        env=plan()
        ok=archived(a.paths[0],"FETCH_HEAD",env) and (latest(env["channel"])!=env["tag"] or active_matches(a.paths[0],"FETCH_HEAD",env) or not may_promote(a.paths[0],"FETCH_HEAD",env))
        print("true" if ok else "false")
    else:
        publish(*a.paths)
