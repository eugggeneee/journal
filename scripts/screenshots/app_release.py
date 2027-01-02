"""Resolve exactly one published Journal release. GitHub latest is never a substitute for an event tag."""
import argparse
import hashlib
import json
import os
import re
import subprocess
from pathlib import Path
from latest import latest

SHA = re.compile(r"[0-9a-f]{40}")
TAGS = {"stable": re.compile(r"v\d+\.\d+\.\d+(?:\.a\d+)?"), "beta": re.compile(r"v\d+\.\d+\.\d+-beta\.\d+")}


def api(route):
    return json.loads(subprocess.check_output(["gh", "api", f"repos/{os.environ['GITHUB_REPOSITORY']}/{route}"]))


def identify(channel, tag, expect="", get=api):
    if channel not in TAGS or not TAGS[channel].fullmatch(tag) or expect and not SHA.fullmatch(expect):
        raise ValueError("Invalid channel, tag or full commit")
    release = get("releases/tags/" + tag)
    if (release["tag_name"] != tag or release["draft"] or not release["published_at"]
            or release["prerelease"] != (channel == "beta") or not isinstance(release["id"], int)):
        raise ValueError("Not a published release of the requested channel")
    obj = get("git/ref/tags/" + tag)["object"]
    for _ in range(8):
        if not SHA.fullmatch(obj["sha"]):
            raise ValueError("Malformed ref")
        if obj["type"] == "commit":
            break
        if obj["type"] != "tag":
            raise ValueError("Not a commit or annotated tag")
        obj = get("git/tags/" + obj["sha"])["object"]
    else:
        raise ValueError("Too many tag indirections")
    commit = obj["sha"]
    if expect and expect != commit:
        raise ValueError("Tag no longer points at the published build")
    names = {f"Journal-{tag}-{platform}.{ext}" for platform, ext in (("android", "apk"), ("ios", "ipa"))}
    assets = {x["name"]: x["digest"] for x in release["assets"] if x["name"] in names and x["state"] == "uploaded"}
    if set(assets) != names or any(not re.fullmatch("sha256:[a-f0-9]{64}", x or "") for x in assets.values()):
        raise ValueError("Missing or unverifiable release binaries")
    return {"channel": channel, "tag": tag, "sha": commit, "release_id": release["id"], "assets": assets}


# Conservative closure: tool scripts/frames, resolution inputs and runner definitions.
# Tagged application source is pinned separately. User-facing root docs do not affect pixel identity.
INPUTS = (".github/workflows/screenshots.yml", ".github/workflows/app-android-screens.yml",
          "scripts/screenshots", "scripts/icons", "scripts/project", "scripts/release",
          ".fvmrc", "pubspec.yaml", "pubspec.lock")


def recipe_digest(repo, commit):
    if not SHA.fullmatch(commit):
        raise ValueError("Invalid trusted recipe commit")
    rows=[]
    for path in INPUTS:
        oid=subprocess.check_output(["git","rev-parse","--verify",f"{commit}:{path}"],cwd=repo,text=True).strip()
        if not SHA.fullmatch(oid):
            raise ValueError("Missing or unusable capture input: "+path)
        rows.append((path,oid))
    return hashlib.sha256(json.dumps(rows,sort_keys=True).encode()).hexdigest()


def release_key(meta, digest, runner):
    if not re.fullmatch("[a-f0-9]{64}",digest) or runner not in ("macos-26-intel","macos-15"):
        raise ValueError("Invalid recipe digest or runner")
    return hashlib.sha256(json.dumps({**meta,"recipeDigest":digest,"iosRunner":runner},sort_keys=True).encode()).hexdigest()


APP_ONLY_LAYOUT = "app-current-v2"
LAYOUT_MARKER = "scripts/project/penpot-layout.txt"


def capture_layout(repo, commit):
    """The committed marker, not a mutable checkout or guessed version number."""
    if not SHA.fullmatch(commit):
        raise ValueError("Invalid recipe revision")
    entry = subprocess.check_output(["git", "ls-tree", commit, "--", LAYOUT_MARKER],
                                    cwd=repo, text=True).strip()
    if not entry:
        return None
    if not re.fullmatch(r"100644 blob [0-9a-f]{40}\t" + re.escape(LAYOUT_MARKER), entry):
        raise ValueError("Invalid committed capture layout marker")
    data = subprocess.check_output(["git", "show", f"{commit}:{LAYOUT_MARKER}"], cwd=repo)
    if data != (APP_ONLY_LAYOUT + "\n").encode():
        raise ValueError("Unreviewed capture layout marker")
    return APP_ONLY_LAYOUT


def select_published_recipe(repo, source, recipe, *, event, smoke=False,
                            artifacts_only=False, penpot=False, resume_run=""):
    """Never instrument a different app/capture architecture as a publication.

    Old released sources can use their own immutable recipe for an explicitly
    non-publishing run if that recipe is complete. A workflow-dispatch handoff
    is authenticated against its event head SHA, so a newer wrapper must not
    promise a publishable historical handoff using a different recipe SHA.
    """
    old, new = capture_layout(repo, source), capture_layout(repo, recipe)
    if source == recipe or (old is None and new is None):
        return recipe  # preserve the pre-migration compatible historical recipe behavior
    if old == new == APP_ONLY_LAYOUT and recipe_digest(repo, source) == recipe_digest(repo, recipe):
        return recipe  # identical committed closure (e.g. README-only change)
    # A real stable release event is authenticated against the published
    # source SHA (not the default branch's workflow SHA). For compatible
    # app-only sources its exact tag can therefore safely produce a gallery
    # even if main has advanced; dispatch/Penpot proof still requires the
    # event recipe closure above.
    exact_release_event = event == "release" and old == new == APP_ONLY_LAYOUT
    if not penpot and not resume_run and (event == "pull_request" or smoke or artifacts_only or exact_release_event):
        try:
            recipe_digest(repo, source)
        except (ValueError, subprocess.CalledProcessError) as error:
            raise ValueError("The published tag lacks a complete compatible historical recipe; "
                             "use its archived gallery or pinned historical workflow") from error
        return source
    raise ValueError("Published source and current capture recipe are incompatible; "
                     "use the exact historical tag workflow/verified archive, not a mixed handoff. "
                     "The current stable/beta gallery and Penpot are unchanged.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--channel", choices=TAGS, required=True)
    parser.add_argument("--tag", default="")
    parser.add_argument("--sha", default="")
    parser.add_argument("--recipe", required=True)
    parser.add_argument("--ios-runner", choices=("macos-26-intel","macos-15"), default="macos-15")
    args = parser.parse_args()
    if not SHA.fullmatch(args.recipe) or args.sha and not args.tag:
        parser.error("Recipe must be a full SHA; source SHA requires an explicit tag")
    repo = Path.cwd()
    meta = identify(args.channel, args.tag or latest(args.channel), args.sha)
    tag = meta["tag"]
    # Fetch the already validated published tag before inspecting committed
    # compatibility markers. Recheck its actual Git object against the API.
    subprocess.run(["git", "fetch", "--filter=blob:none", "--no-tags", "--depth=1",
                    "origin", f"refs/tags/{tag}:refs/tags/{tag}"], cwd=repo, check=True)
    actual = subprocess.check_output(["git", "rev-parse", f"{tag}^{{commit}}"], cwd=repo, text=True).strip()
    if actual != meta["sha"]:
        raise ValueError("Published tag changed during recipe selection")
    recipe = select_published_recipe(repo, meta["sha"], args.recipe,
        event=os.environ.get("GITHUB_EVENT_NAME", ""),
        smoke=os.environ.get("REQUESTED_SMOKE") == "true",
        artifacts_only=os.environ.get("ARTIFACTS_ONLY") == "true",
        penpot=os.environ.get("REQUESTED_PENPOT") == "true",
        resume_run=os.environ.get("REQUESTED_RESUME", ""))
    digest = recipe_digest(repo, recipe)
    key = release_key(meta,digest,args.ios_runner)
    outputs = {"tag":meta["tag"],"sha":meta["sha"],"recipe":recipe,"digest":digest,"runner":args.ios_runner,"key":key}
    print(json.dumps({**meta,**outputs},ensure_ascii=False))
    if os.environ.get("GITHUB_OUTPUT"):
        with Path(os.environ["GITHUB_OUTPUT"]).open("a") as out:
            for k, v in outputs.items():
                print(f"{k}={v}", file=out)

if __name__ == "__main__":
    main()
