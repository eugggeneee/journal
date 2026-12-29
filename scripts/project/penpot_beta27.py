"""Read-only exact native release, gallery and widget artifact receipts."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

import penpot_current_gate as gate
import penpot_beta25_artifacts as artifacts
from app_release import identify, recipe_digest, release_key, api

TAG = "v1.1.1-beta.27"
NEW = "Journal-1.1.1-beta.27"
REPO = "eugggeneee/journal"
DEVICES = artifacts.DEVICES
SHA40 = gate.SHA40
SHA64 = gate.SHA64


def require(condition, message):
    if not condition:
        raise ValueError(message)


def run_id(value):
    require(isinstance(value, str) and re.fullmatch(r"[1-9][0-9]{0,18}", value), "Invalid workflow run ID")
    return int(value)


def exact_run(rid, source, paths, *, release_tag=None):
    run = api(f"actions/runs/{rid}")
    repos = [run.get(k) or {} for k in ("repository", "head_repository")]
    trusted = run.get("head_branch") == "main" and run.get("event") == "workflow_dispatch"
    if release_tag is not None:
        trusted |= (run.get("head_branch") == release_tag and
                    (run.get("event") == "workflow_dispatch" or
                     (run.get("event") == "push" and run.get("path") == ".github/workflows/release.yml")))
    require(run.get("id") == rid and run.get("head_sha") == source
            and run.get("path") in paths and trusted
            and run.get("status") == "completed" and run.get("conclusion") == "success"
            and type(run.get("run_attempt")) is int and run["run_attempt"] > 0
            and all(r.get("full_name", "").lower() == REPO for r in repos)
            and repos[0].get("id") == repos[1].get("id") and type(repos[0].get("id")) is int,
            "Workflow is not a successful exact same-repository main-head run")
    return run


def latest_jobs(rid):
    response = api(f"actions/runs/{rid}/jobs?filter=latest&per_page=100")
    jobs = response.get("jobs", [])
    require(response.get("total_count") == len(jobs)
            and len({j["name"] for j in jobs}) == len(jobs), "Incomplete latest-job inventory")
    return jobs


def native_receipts(rid, source, *, release_tag=None):
    paths = {".github/workflows/release.yml", ".github/workflows/widget-probes.yml"}
    run = exact_run(rid, source, paths, release_tag=release_tag) if release_tag is not None else exact_run(rid, source, paths)
    jobs = latest_jobs(rid)
    listed = api(f"actions/runs/{rid}/artifacts?per_page=100")
    found = listed.get("artifacts", [])
    require(listed.get("total_count") == len(found), "Incomplete native artifact inventory")
    receipts = {}
    seen = set()
    for device in DEVICES:
        apple = device in ("iPhone", "iPad")
        name = f"widget-v2-ios-render-{device}-{rid}" if apple else f"widget-v2-android-{device}-{rid}"
        job = f"{'apple' if apple else 'android'} ({device})"
        if run["path"] == ".github/workflows/release.yml":
            job = "native / " + job
        steps = (("Render entire native family and state matrix", "Verify every planned image and record exact source",
                  "Preserve full verified native matrix") if apple else
                 ("Verify every Android matrix image and record exact source", "Preserve full verified Android matrix"))
        jid = gate.successful_job(jobs, job, steps)
        matching = [a for a in found if a.get("name") == name]
        require(matching and all(type(a.get("id")) is int and a["id"] > 0
                                 and isinstance(a.get("created_at"), str) and a["created_at"]
                                 for a in matching)
                and len({a["id"] for a in matching}) == len(matching),
                f"Missing or malformed native artifact: {device}")
        # A failed-jobs rerun can leave an older artifact with the same name.
        # Always bind the latest upload; never fall back to an old one.
        a = max(matching, key=lambda a: (a["created_at"], a["id"]))
        aid = a.get("id")
        require(type(aid) is int and aid > 0 and aid not in seen, "Invalid native artifact identity")
        seen.add(aid)
        remote = api(f"actions/artifacts/{aid}")
        wr = remote.get("workflow_run") or {}
        size, digest = remote.get("size_in_bytes"), remote.get("digest")
        require(all(remote.get(k) == a.get(k) for k in ("id", "name", "digest", "size_in_bytes", "expired", "created_at"))
                and wr.get("id") == rid and wr.get("head_sha") == source
                and wr.get("head_branch") == run["head_branch"] and wr.get("repository_id") == run["repository"]["id"]
                and wr.get("head_repository_id") == run["repository"]["id"] and remote.get("expired") is False
                and type(size) is int and 0 < size <= artifacts.MAX_BYTES
                and isinstance(digest, str) and artifacts.SHA.fullmatch(digest),
                f"Wrong, expired or unverified native artifact: {device}")
        receipts[device] = dict(id=aid, name=name, digest=digest, size=size, run=rid, jobId=jid)
    return dict(id=rid, runAttempt=run["run_attempt"], url=run["html_url"], headSha=source), receipts


def plan():
    require(os.environ.get("GITHUB_REPOSITORY") == REPO, "Wrong repository")
    source, gallery, key = [os.environ[k] for k in ("SOURCE_SHA", "GALLERY_SHA", "GALLERY_KEY")]
    require(SHA40.fullmatch(source) and SHA40.fullmatch(gallery) and SHA64.fullmatch(key),
            "Exact source, gallery revision and archive key required")
    meta = identify("beta", TAG, source)
    release = api(f"releases/tags/{TAG}")
    actual = sorted([dict(name=a["name"], digest=a["digest"], size=a["size"])
                     for a in release["assets"]], key=lambda a: a["name"])
    require(release["id"] == meta["release_id"] and release["tag_name"] == TAG
            and release["prerelease"] is True and release["draft"] is False and release["published_at"]
            and len(actual) == 2 and {a["name"]: a["digest"] for a in actual} == meta["assets"]
            and all(type(a["size"]) is int and a["size"] > 0 for a in actual)
            and all(a["state"] == "uploaded" for a in release["assets"]), "Published binaries changed")
    pub_id = run_id(os.environ["RELEASE_RUN"])
    pub_run = exact_run(pub_id, source, {".github/workflows/release.yml"})
    jobs = latest_jobs(pub_id)
    gate.successful_job(jobs, "Подтвердить обязательные проверки", ("Не считать пропуск успешной проверкой",))
    gate.successful_job(jobs, "Публикация релиза", ("Контрольные суммы", "Создать релиз и приложить файлы"))
    publication = dict(schema="journal-published-release-v1", tag=TAG, sourceRevision=source,
                       releaseId=meta["release_id"], publishedAt=release["published_at"],
                       assets=actual, releaseURL=release["html_url"])
    path = f"app-screens/releases/{TAG}/{key}"
    index = gate.raw(gallery, f"app-screens/index/{key}.json")
    active = gate.raw(gallery, "app-screens/channels/beta.json")
    record = index["release"]
    require(record["tag"] == TAG and record["source"] == source and record["key"] == key
            and record["channel"] == "beta" and index["published"] == meta
            and active["path"] == path and active["tree"] == index["tree"]
            and active["published"] == meta and active["release"] == record,
            "Gallery is not the active exact published beta archive")
    require(gate.git("rev-parse", f"{gallery}:{path}") == index["tree"]
            and gate.git("rev-parse", f"{gallery}:pack/beta") == active["galleryTree"],
            "Gallery tree mismatch")
    recipe = record["recipe"]
    require(SHA40.fullmatch(recipe) and recipe_digest(Path.cwd(), recipe) == record["digest"]
            and release_key(meta, record["digest"], record["runner"]) == key,
            "Gallery recipe mismatch")
    require(gate.git("show", f"{source}:scripts/screenshots/landscape-layout.txt") == "landscape-v1",
            "Complete wide native gallery required")
    widget_run, files = native_receipts(run_id(os.environ["WIDGET_RUN"]), source)
    return {**index, "path": path, "galleryCommit": gallery, "publication": publication,
            "releaseRun": dict(id=pub_id, attempt=pub_run["run_attempt"], headSha=source),
            "widgetSourceRevision": source, "widgetRun": widget_run, "widgetArtifacts": files}


def load_live(plan_path):
    saved = json.loads(plan_path.read_text())
    require(saved == plan(), "Release, gallery or native receipt changed")
    return saved


def extract(data, output):
    require(output.parent.is_dir() and not output.exists() and not output.is_symlink(),
            "Native widget output must be new")
    with tempfile.TemporaryDirectory(prefix="native-artifacts-", dir=output.parent) as tmp:
        area = Path(tmp)
        stage = area / "stage"
        stage.mkdir()
        for device in DEVICES:
            receipt = data["widgetArtifacts"][device]
            path = area / f"{device}.zip"
            with path.open("xb") as stream:
                subprocess.run(["gh", "api", "--method", "GET",
                                f"repos/{REPO}/actions/artifacts/{receipt['id']}/zip"], stdout=stream, check=True)
            artifacts.check_zip(path, receipt)
            artifacts.extract_device(path, stage, device)
            path.unlink()
        require(set(p.name for p in stage.iterdir()) == set(DEVICES), "Incomplete native source extraction")
        stage.rename(output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    verbs = parser.add_subparsers(dest="verb", required=True)
    for name in ("plan", "recheck", "extract"):
        command = verbs.add_parser(name)
        command.add_argument("plan", type=Path)
        if name == "extract":
            command.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.verb == "plan":
        gate.dump(args.plan, plan())
        return
    data = load_live(args.plan)
    if args.verb == "extract":
        extract(data, args.output)


if __name__ == "__main__":
    main()
