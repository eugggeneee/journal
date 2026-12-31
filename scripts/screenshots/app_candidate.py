"""Read-only gallery QA of an exact open beta PR head or its owner-verified main merge.

This mode has no release ID or installer digests and derives a distinct capture
key. It cannot satisfy the normal published-release resolver or publication job.
"""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess

from merged_qa import identify as identify_merged
from app_release import SHA, TAGS, api, recipe_digest, release_key


def identify_candidate(*, repository, event, ref, event_sha, source, recipe,
                       tag, channel, pr, version, artifacts_only, smoke,
                       resume_run, get=api, actor="", triggering_actor="", workflow_sha=""):
    if (event != "workflow_dispatch" or not artifacts_only or smoke or resume_run
            or channel != "beta" or not TAGS["beta"].fullmatch(tag)
            or not re.fullmatch(r"[1-9][0-9]*", pr)
            or not all(SHA.fullmatch(value) for value in (event_sha, source, recipe))
            or source != event_sha or recipe != source
            or not ref.startswith("refs/heads/")
            or not re.fullmatch(re.escape(tag[1:]) + r"\+[1-9][0-9]*", version)):
        raise ValueError("Candidate QA requires an exact artifact-only beta dispatch")
    if ref == "refs/heads/main":
        merged = identify_merged(repository=repository, event=event, ref=ref, actor=actor,
            triggering_actor=triggering_actor, source=source, recipe=recipe, event_sha=event_sha, workflow_sha=workflow_sha, pr=pr, get=get)
        return {"captureMode": "merged-candidate-qa", "candidatePR": int(pr),
                "reviewedHead": merged["reviewed_head"], "baseline": merged["baseline"],
                "channel": channel, "tag": tag, "sha": source}
    pull = get("pulls/" + pr)
    head, base = pull.get("head") or {}, pull.get("base") or {}
    if (str(pull.get("number")) != pr or pull.get("state") != "open"
            or head.get("sha") != source or ref != "refs/heads/" + str(head.get("ref"))
            or (head.get("repo") or {}).get("full_name") != repository
            or (base.get("repo") or {}).get("full_name") != repository
            or base.get("ref") != "main"):
        raise ValueError("Candidate source is not exact same-repository open PR head targeting main")
    return {"captureMode": "candidate-qa", "candidatePR": int(pr),
            "channel": channel, "tag": tag, "sha": source}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--sha", required=True)
    parser.add_argument("--recipe", required=True)
    parser.add_argument("--channel", required=True)
    parser.add_argument("--pr", required=True)
    parser.add_argument("--ios-runner", choices=("macos-26-intel", "macos-15"), required=True)
    args = parser.parse_args()
    repo = Path.cwd()
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=repo, text=True).strip()
    if head != args.recipe or not SHA.fullmatch(head):
        raise ValueError("Candidate recipe checkout changed")
    spec = subprocess.check_output(["git", "show", f"{head}:pubspec.yaml"], cwd=repo, text=True)
    match = re.search(r"^version:\s*(\S+)\s*$", spec, re.M)
    if not match:
        raise ValueError("Missing candidate version")
    meta = identify_candidate(workflow_sha=os.environ["GITHUB_WORKFLOW_SHA"],
        actor=os.environ["GITHUB_ACTOR"], triggering_actor=os.environ["GITHUB_TRIGGERING_ACTOR"],
        repository=os.environ["GITHUB_REPOSITORY"],
        event=os.environ["GITHUB_EVENT_NAME"], ref=os.environ["GITHUB_REF"],
        event_sha=os.environ["GITHUB_SHA"], source=args.sha, recipe=args.recipe,
        tag=args.tag, channel=args.channel, pr=args.pr, version=match.group(1),
        artifacts_only=os.environ.get("ARTIFACTS_ONLY") == "true",
        smoke=os.environ.get("REQUESTED_SMOKE") == "true",
        resume_run=os.environ.get("REQUESTED_RESUME", ""))
    digest = recipe_digest(repo, args.recipe)
    key = release_key(meta, digest, args.ios_runner)
    outputs = {"tag": args.tag, "sha": args.sha, "recipe": args.recipe,
               "digest": digest, "runner": args.ios_runner, "key": key, "candidate": "true"}
    print(json.dumps({**meta, **outputs}, ensure_ascii=False))
    with Path(os.environ["GITHUB_OUTPUT"]).open("a") as out:
        for k, v in outputs.items():
            print(f"{k}={v}", file=out)


if __name__ == "__main__":
    main()
