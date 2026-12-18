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


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--channel", choices=TAGS, required=True)
    parser.add_argument("--tag", default="")
    parser.add_argument("--sha", default="")
    parser.add_argument("--recipe", required=True)
    args = parser.parse_args()
    if not SHA.fullmatch(args.recipe) or args.sha and not args.tag:
        parser.error("Recipe must be a full SHA; source SHA requires an explicit tag")
    meta = identify(args.channel, args.tag or latest(args.channel), args.sha)
    meta["recipe"] = args.recipe
    key = hashlib.sha256(json.dumps(meta, sort_keys=True).encode()).hexdigest()
    outputs = {"tag": meta["tag"], "sha": meta["sha"], "recipe": args.recipe, "key": key}
    print(json.dumps({**meta, "key": key}, ensure_ascii=False))
    if os.environ.get("GITHUB_OUTPUT"):
        with Path(os.environ["GITHUB_OUTPUT"]).open("a") as out:
            for k, v in outputs.items():
                print(f"{k}={v}", file=out)

if __name__ == "__main__":
    main()
