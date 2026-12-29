"""Stage a verified complete gallery; only a local authenticated owner may publish."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from contextlib import contextmanager
from latest import latest
from app_capture import complete, identity
from app_release import identify, api, SHA, release_key, recipe_digest
import pack as legacy_pack
from pack import validate_publication
from app_restore import trusted_run
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"project"))
from owner_artifact import (check_owner_commit, extract, owner_account, require, run_receipt)

HANDOFF="gallery-owner-handoff"
WORKFLOW=".github/workflows/screenshots.yml"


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


def stage(originals,pack,app,repo,android):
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
    require(not repo.exists() and not repo.is_symlink(), "Gallery staging directory must be new")
    git("init","-q","-b","screenshots",str(repo))
    git("remote","add","origin",host,cwd=repo)
    # Do not download all previous large PNGs to update a two-file pointer.
    git("sparse-checkout","init","--no-cone",cwd=repo)
    paths=[f"/{archive}/",f"/app-screens/index/{key}.json",f"/app-screens/channels/{channel}.json","/pack/README.md",f"/pack/{channel}/"]
    git("sparse-checkout","set","--no-cone",*paths,cwd=repo)
    git("fetch","--depth=1","--filter=blob:none","origin","refs/heads/screenshots",cwd=repo)
    git("reset","--hard","FETCH_HEAD",cwd=repo)
    base=git("rev-parse","HEAD",cwd=repo)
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
            return dict(base=base,tree=git("write-tree",cwd=repo),release=env,published=meta,
                        promote=False,changed=False)  # Keep original pack and pointer.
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
    changed=bool(git("diff","--cached","--name-only",cwd=repo))
    final=git("write-tree",cwd=repo)
    if promote and latest(channel)!=tag:
        raise ValueError("Latest release changed during staging; restage without moving its pointer")
    now=identify(channel,tag,source)
    if now!=meta or release_key(now,env["digest"],env["runner"])!=key:
        raise ValueError("Published tag or assets changed before owner handoff")
    return dict(base=base,tree=final,release=env,published=meta,promote=promote,changed=changed)


def seal(originals,pack,app,repo,android,out):
    receipt=stage(originals,pack,app,repo,android)
    require(not out.exists() and not out.is_symlink(), "New immutable owner handoff required")
    out.mkdir()
    for key,path in (("originals",originals),("pack",pack),("android",android)):
        shutil.copytree(path,out/key)
    document=dict(schema="journal-gallery-owner-handoff-v1",run=int(os.environ["GITHUB_RUN_ID"]),
                  landscape=os.environ["LANDSCAPE"],**receipt)
    (out/"handoff.json").write_text(json.dumps(document,sort_keys=True,indent=2)+"\n")
    print("Complete verified owner handoff; screenshots branch has not been published.")


@contextmanager
def handoff_environment(data):
    release=data['release']
    values=dict(zip(("TAG","SOURCE_SHA","RECIPE_SHA","RELEASE_KEY","GALLERY_CHANNEL","RECIPE_DIGEST",
                     "CAPTURE_RUNNER"),(release[k] for k in ("tag","source","recipe","key","channel","digest","runner"))))
    values['LANDSCAPE']=data['landscape']
    old={k:os.environ.get(k) for k in (*values,"CHANNEL")}
    # pack.py snapshots the layout on import (the capture runner has LANDSCAPE
    # already). Local owner commands read it from the authenticated receipt.
    old_layout=(legacy_pack.LANDSCAPE,legacy_pack.SCHEMA)
    try:
        os.environ.update(values)
        legacy_pack.LANDSCAPE=values['LANDSCAPE']=='true'
        legacy_pack.SCHEMA='gallery-v6-compact' if legacy_pack.LANDSCAPE else 'gallery-v4'
        yield
    finally:
        legacy_pack.LANDSCAPE,legacy_pack.SCHEMA=old_layout
        for k,v in old.items():
            if v is None: os.environ.pop(k,None)
            else: os.environ[k]=v


@contextmanager
def authenticated_handoff(run,archive,app):
    repository=os.environ['GITHUB_REPOSITORY']
    event,receipt=run_receipt(api,repository,run,WORKFLOW,HANDOFF,'publish','Сохранить проверенный пакет владельцу')
    with tempfile.TemporaryDirectory(prefix="journal-gallery-handoff-") as temp:
        data_root=Path(temp)/"data"
        extract(archive,receipt,data_root,{"originals","pack","android"},{"handoff.json"})
        data=json.loads((data_root/"handoff.json").read_bytes())
        require(data.get('schema')=='journal-gallery-owner-handoff-v1' and data.get('run')==run
                and data.get('landscape') in ('true','false') and SHA.fullmatch(data.get('base',''))
                and SHA.fullmatch(data.get('tree','')) and type(data.get('promote')) is bool
                and type(data.get('changed')) is bool, "Invalid owner handoff manifest")
        release=data.get('release',{})
        require(trusted_run(event,repository,release['tag'],release['source'],release['recipe']),
                "Owner handoff provenance does not match the release recipe")
        require(git("rev-parse","HEAD")==release['recipe'] and git("rev-parse","HEAD",cwd=app)==release['source'],
                "Check out the exact reviewed recipe and release source first")
        require(not git("status","--porcelain") and not git("status","--porcelain",cwd=app),
                "Owner recipe and release checkouts must be clean")
        with handoff_environment(data):
            require(identify(release['channel'],release['tag'],release['source'])==data['published'],
                    "Published tag or assets changed after the verified handoff")
            yield data,data_root


def staged_handoff(data,root,app,repo):
    result=stage(root/"originals",root/"pack",app,repo,root/"android")
    require(result['release']==data['release'] and result['published']==data['published'],
            "Owner handoff release identity changed")
    # A branch change is allowed only after a fresh full staging and explicit review.
    if result['base']==data['base'] and result['promote']==data['promote']:
        require(result['tree']==data['tree'] and result['changed']==data['changed'],
                "Same-base owner handoff tree mismatch")
    return result


def owner_stage(run,archive,app,repo):
    require(os.environ.get('GITHUB_ACTIONS')!='true', "Use the local owner handoff, not Actions")
    with authenticated_handoff(run,archive,app) as (data,root):
        print(json.dumps(staged_handoff(data,root,app,repo),sort_keys=True))


def owner_publish(run,archive,app,repo):
    require(os.environ.get('GITHUB_ACTIONS')!='true', "Actions cannot publish Git commits")
    repository=os.environ['GITHUB_REPOSITORY']
    emails=owner_account(repository)
    check_owner_commit(repo,emails)
    require(not git("status","--porcelain",cwd=repo), "Owner commit must have a clean worktree")
    host=f"https://github.com/{repository}.git"
    require(git("config","--get","remote.origin.url",cwd=repo)==host, "Unexpected gallery remote")
    with authenticated_handoff(run,archive,app) as (data,root):
        with tempfile.TemporaryDirectory(prefix="journal-gallery-verify-") as temp:
            staged=staged_handoff(data,root,app,Path(temp)/"gallery")
        parent=git("rev-list","--parents","-n1","HEAD",cwd=repo).split()
        require(staged['changed'] and len(parent)==2 and parent[1]==staged['base']
                and git("rev-parse","HEAD^{tree}",cwd=repo)==staged['tree'],
                "Owner commit must exactly match fresh verified staging; review or restage")
        tag,source,channel=map(staged['release'].get,("tag","source","channel"))
        require(not staged['promote'] or latest(channel)==tag, "Channel advanced; restage without moving its pointer")
        require(identify(channel,tag,source)==staged['published'], "Published tag/assets changed before owner push")
        remote=git("ls-remote","--exit-code","origin","refs/heads/screenshots",cwd=repo).split()
        require(remote==[staged['base'],"refs/heads/screenshots"], "Gallery changed concurrently; restage")
        # The owner has committed the reviewed tree with their own authentic Git identity.
        # Normal fast-forward only; never force push. The local Git credentials belong to the owner.
        git("push","origin","HEAD:refs/heads/screenshots",cwd=repo)
        readback=git("ls-remote","--exit-code","origin","refs/heads/screenshots",cwd=repo).split()
        require(readback==[parent[0],"refs/heads/screenshots"], "Owner publication not confirmed")
        git("fetch","--depth=1","--filter=blob:none","origin","refs/heads/screenshots",cwd=repo)
        require(git("rev-parse","FETCH_HEAD^{tree}",cwd=repo)==staged['tree']
                and archived(repo,"FETCH_HEAD",staged['release'])
                and (not staged['promote'] or active_matches(repo,"FETCH_HEAD",staged['release'])),
                "Published gallery tree/index readback failed")
        print(f"Verified owner publication: {parent[0]}")


if __name__=="__main__":
    p=argparse.ArgumentParser()
    verbs=p.add_subparsers(dest='verb',required=True)
    ready=verbs.add_parser('ready'); ready.add_argument('repo',type=Path)
    seal_cmd=verbs.add_parser('seal-owner')
    for name in ('originals','pack','app','repo','android','out'):
        seal_cmd.add_argument(name,type=Path)
    for name in ('owner-stage','owner-publish'):
        cmd=verbs.add_parser(name); cmd.add_argument('run',type=int)
        for path in ('archive','app','repo'):cmd.add_argument(path,type=Path)
    a=p.parse_args()
    if a.verb=="ready":
        env=plan()
        ok=archived(a.repo,"FETCH_HEAD",env) and (latest(env["channel"])!=env["tag"] or active_matches(a.repo,"FETCH_HEAD",env) or not may_promote(a.repo,"FETCH_HEAD",env))
        print("true" if ok else "false")
    elif a.verb=='seal-owner':
        seal(a.originals,a.pack,a.app,a.repo,a.android,a.out)
    elif a.verb=='owner-stage':
        owner_stage(a.run,a.archive,a.app,a.repo)
    else:
        owner_publish(a.run,a.archive,a.app,a.repo)
