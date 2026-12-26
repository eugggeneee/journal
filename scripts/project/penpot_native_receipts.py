"""Bind the current Penpot native pages to an exact published Release.

GitHub API metadata authenticates the run and its four successful native
uploads. The ZIP bytes are pinned before extraction; the release's acceptance
oracle rechecks every capture, including native Configure Activity evidence.
A locally saved receipt is not an authority on its own: CI re-authenticates it
with --verify-only before publishing the atlas.
"""
from __future__ import annotations

import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[1]
sys.path.insert(0, str(HERE.parent / "acceptance"))
from verify import verify as verify_native  # noqa: E402

SCHEMA = "journal-penpot-native-v1"
SHA = re.compile(r"[0-9a-f]{40}")
DIGEST = re.compile(r"sha256:[0-9a-f]{64}")
TAG = re.compile(r"v\d+\.\d+\.\d+-beta\.\d+")
REPO = re.compile(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+")
SAFE_PATH = re.compile(r"[A-Za-z0-9_.\-/]+")
# Bound extraction of authenticated *and* malformed archives.
MAX_ZIP = 256 << 20
MAX_MEMBER = 32 << 20
MAX_EXPANDED = 512 << 20
MAX_ENTRIES = 2000

DEVICES = {
    "iPhone": ("iphone", "native / apple (iPhone)", "widget-v2-ios-render-iPhone", True),
    "iPad": ("ipad", "native / apple (iPad)", "widget-v2-ios-render-iPad", True),
    "pixel_6": ("pixel", "native / android (pixel_6)", "widget-v2-android-pixel_6", False),
    "pixel_tablet": ("tablet", "native / android (pixel_tablet)", "widget-v2-android-pixel_tablet", False),
}
APPLE = ("Render entire native family and state matrix",
         "Verify every planned image and record exact source",
         "Preserve full verified native matrix")
ANDROID = ("Verify every Android matrix image and record exact source",
           "Preserve full verified Android matrix")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def positive(value):
    return type(value) is int and value > 0


def parse_json(raw):
    def pairs(items):
        result = {}
        for key, value in items:
            require(key not in result, f"Duplicate JSON key: {key}")
            result[key] = value
        return result

    def constant(value):
        raise ValueError(f"Invalid JSON constant: {value}")

    return json.loads(raw, object_pairs_hook=pairs, parse_constant=constant)


def digest_file(path: Path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def utc(value):
    require(isinstance(value, str) and value.endswith("Z"), "Missing UTC provenance time")
    stamp = datetime.fromisoformat(value[:-1] + "+00:00")
    return stamp


def exact_one(items, match, what):
    chosen = [item for item in items if match(item)]
    require(len(chosen) == 1, f"Missing or conflicting {what}")
    return chosen[0]


def complete_page(data, key):
    rows = data[key]
    require(isinstance(rows, list) and data.get("total_count") == len(rows) <= 100,
            f"Incomplete GitHub {key} listing")
    ids = [row["id"] for row in rows]
    require(all(map(positive, ids)) and len(ids) == len(set(ids)), f"Invalid {key} identities")
    return rows


def successful(job, names, run_id, attempt, source):
    require(job.get("run_id") == run_id and job.get("head_sha") == source
            and job.get("workflow_name") == "Release" and job.get("status") == "completed"
            and job.get("conclusion") == "success" and positive(job.get("run_attempt"))
            and job["run_attempt"] <= attempt, f"Not a successful exact-source job: {job.get('name')}")
    start, end = utc(job["started_at"]), utc(job["completed_at"])
    last = start
    step = None
    for name in names:
        step = exact_one(job["steps"], lambda s: s.get("name") == name, f"job step {name}")
        require(step.get("status") == "completed" and step.get("conclusion") == "success"
                and last <= utc(step["started_at"]) <= utc(step["completed_at"]) <= end,
                f"Skipped, failed or unordered proof step: {name}")
        last = utc(step["completed_at"])
    return step


def gather_receipt(get, repository: str, run_id: int, tag: str, source: str):
    """Read authenticated GitHub metadata (inject get for offline tests)."""
    require(REPO.fullmatch(repository) and positive(run_id) and TAG.fullmatch(tag)
            and SHA.fullmatch(source), "Invalid repository, run ID, beta tag or full source revision")
    release = get("releases/tags/" + tag)
    require(release.get("tag_name") == tag and release.get("draft") is False
            and release.get("prerelease") is True and positive(release.get("id")),
            "Not the requested published beta")
    published = utc(release["published_at"])
    ref = get("git/ref/tags/" + tag)
    require(ref.get("ref") == "refs/tags/" + tag, "Unexpected release tag reference")
    obj = ref["object"]
    for _ in range(8):
        require(SHA.fullmatch(obj["sha"]), "Malformed tag target")
        if obj["type"] == "commit":
            break
        require(obj["type"] == "tag", "Tag does not resolve to a commit")
        obj = get("git/tags/" + obj["sha"])["object"]
    else:
        raise ValueError("Too many tag indirections")
    require(obj["sha"] == source, "Published release tag points elsewhere")
    assets = release["assets"]
    names = {f"Journal-{tag}-{platform}.{ext}" for platform, ext in (("android", "apk"), ("ios", "ipa"))}
    require(len(assets) == 2 and {a["name"] for a in assets} == names
            and all(a.get("state") == "uploaded" and positive(a.get("size"))
                    and DIGEST.fullmatch(a.get("digest") or "") for a in assets),
            "Release must contain exactly the authenticated APK and IPA")

    run = get(f"actions/runs/{run_id}")
    repository_id = run["repository"]["id"]
    attempt = run["run_attempt"]
    require(run.get("id") == run_id and run.get("name") == "Release"
            and run.get("path") == ".github/workflows/release.yml"
            and run.get("event") == "workflow_dispatch"
            and run.get("head_sha") == source and run.get("head_branch") == "main"
            and run.get("status") == "completed" and run.get("conclusion") == "success"
            and positive(repository_id) and positive(attempt)
            and positive(run.get("workflow_id"))
            and run["repository"]["full_name"].lower() == repository.lower()
            and run["head_repository"]["full_name"].lower() == repository.lower()
            and run["head_repository"]["id"] == repository_id,
            "The supplied run is not the successful official Release of the exact source")
    exact_one(run["referenced_workflows"],
              lambda w: w.get("path") == f"{repository}/.github/workflows/widget-probes.yml@{source}"
              and w.get("sha") == source, "exact-source native reusable workflow")

    jobs = complete_page(get(f"actions/runs/{run_id}/jobs?filter=latest&per_page=100"), "jobs")
    publish_job = exact_one(jobs, lambda j: j.get("name") == "Публикация релиза", "release publication job")
    step = successful(publish_job, ("Создать релиз и приложить файлы",), run_id, attempt, source)
    require(utc(step["started_at"]) <= published <= utc(step["completed_at"]),
            "Published release was not created by this successful Release job")

    artifacts = complete_page(get(f"actions/runs/{run_id}/artifacts?per_page=100"), "artifacts")
    chosen = []
    for device, (profile, job_name, prefix, apple) in DEVICES.items():
        job = exact_one(jobs, lambda j: j.get("name") == job_name, job_name)
        step = successful(job, APPLE if apple else ANDROID, run_id, attempt, source)
        name = f"{prefix}-{run_id}"
        artifact = exact_one(artifacts, lambda a: a.get("name") == name, name)
        origin = artifact.get("workflow_run") or {}
        created = utc(artifact["created_at"])
        require(artifact.get("expired") is False and positive(artifact.get("size_in_bytes"))
                and artifact["size_in_bytes"] <= MAX_ZIP and DIGEST.fullmatch(artifact.get("digest") or "")
                and origin.get("id") == run_id and origin.get("head_sha") == source
                and origin.get("repository_id") == repository_id
                and origin.get("head_repository_id") == repository_id
                and origin.get("head_branch") == "main"
                and utc(step["started_at"]) <= created <= utc(step["completed_at"]),
                f"Unauthenticated or conflicting native upload: {name}")
        chosen.append(dict(device=device, profile=profile, id=artifact["id"], name=name,
                           digest=artifact["digest"], size=artifact["size_in_bytes"],
                           jobId=job["id"], jobAttempt=job["run_attempt"]))
    require(len({a["id"] for a in chosen}) == len(DEVICES), "Repeated native artifact identity")
    return dict(schema=SCHEMA, repository=repository, sourceRevision=source, tag=tag,
                releaseId=release["id"], runId=run_id, runAttempt=attempt,
                artifacts=chosen)


def archive_entries(z: zipfile.ZipFile, device: str):
    infos = z.infolist()
    require(0 < len(infos) <= MAX_ENTRIES, "Excessive/missing archive contents")
    names = set()
    expanded = 0
    for info in infos:
        name = info.filename
        path = PurePosixPath(name)
        # Disallow normalization (including "..", drive names, empty pieces,
        # aliases and NUL-truncated paths), non-regular files and encrypted data.
        require(info.orig_filename == name and SAFE_PATH.fullmatch(name)
                and path.as_posix() == name and all(p not in ("", ".", "..") for p in path.parts)
                and len(path.parts) >= 2 and path.parts[0] == device and not info.is_dir()
                and stat.S_IFMT(info.external_attr >> 16) in (0, stat.S_IFREG)
                and not (info.flag_bits & 1), f"Unsafe artifact path/type: {name!r}")
        require(name.casefold() not in names and 0 <= info.file_size <= MAX_MEMBER,
                "Colliding or excessive ZIP member")
        names.add(name.casefold())
        expanded += info.file_size
        require(expanded <= MAX_EXPANDED, "Excessive expanded artifact size")
    for name in names:
        require(not any(parent.as_posix() in names for parent in PurePosixPath(name).parents),
                "Conflicting ZIP file and parent directory")
    return infos


def require_pinned(path: Path, entry):
    require(path.is_file() and not path.is_symlink() and path.stat().st_size == entry["size"]
            and "sha256:" + digest_file(path) == entry["digest"], f"Wrong archive digest/size: {path.name}")


def extract(path: Path, root: Path, entry):
    require_pinned(path, entry)
    with zipfile.ZipFile(path) as z:
        for info in archive_entries(z, entry["device"]):
            target = root / info.filename
            target.parent.mkdir(parents=True, exist_ok=True)
            with z.open(info) as inp, target.open("xb") as out:
                shutil.copyfileobj(inp, out, length=1 << 20)


def verify_files(root: Path, entry):
    """An extracted cache may not diverge from the pinned ZIP's bytes."""
    device = root / entry["device"]
    path = root / "archives" / f"{entry['id']}.zip"
    require(not path.parent.is_symlink() and device.is_dir() and not device.is_symlink(),
            "Native archive/device cache is missing or symlinked")
    require_pinned(path, entry)
    actual = set()
    for file in device.rglob("*"):
        require(not file.is_symlink() and (file.is_file() or file.is_dir()),
                f"Unsafe local artifact member: {file}")
        if file.is_file():
            actual.add(file.relative_to(root).as_posix())
    with zipfile.ZipFile(path) as z:
        infos = archive_entries(z, entry["device"])
        require(actual == {i.filename for i in infos}, "Extracted archive missing or extra members")
        for info in infos:
            file = root / info.filename
            require(file.stat().st_size == info.file_size, f"Changed artifact extent: {info.filename}")
            with z.open(info) as stream:
                expected = hashlib.file_digest(stream, "sha256").hexdigest()
            require(digest_file(file) == expected, f"Changed artifact member: {info.filename}")
    return device


def verified_manifest(device: Path, source: str):
    # Use the release's actual independent verifier, not just self-reported
    # manifest counts or superficial PNG validation. It writes manifest.json;
    # regenerate in an isolated folder so concurrent checks cannot mutate the
    # authentic originals or leave a stale/malformed manifest if interrupted.
    path = device / "manifest.json"
    original = parse_json(path.read_bytes())
    require(original.get("sha") == source, f"Wrong native manifest source: {device.name}")
    for file in device.rglob("*.json"):
        parse_json(file.read_bytes())
    with tempfile.TemporaryDirectory(prefix="native-verifier-") as tmp:
        scratch = Path(tmp) / device.name
        scratch.mkdir()
        for child in device.iterdir():
            if child.name != "manifest.json":
                (scratch / child.name).symlink_to(child.resolve(), target_is_directory=child.is_dir())
        verify_native(scratch, source)
        checked = parse_json((scratch / "manifest.json").read_bytes())
        require(checked == original, f"Native manifest contradicts independent verification: {device.name}")
    return original


def validate_receipt(receipt, source, *, need_manifest_hash=True):
    require(receipt.get("schema") == SCHEMA and receipt.get("sourceRevision") == source
            and SHA.fullmatch(source) and REPO.fullmatch(receipt.get("repository") or "")
            and TAG.fullmatch(receipt.get("tag") or "")
            and all(positive(receipt.get(k)) for k in ("releaseId", "runId", "runAttempt")),
            "Invalid saved native receipt")
    entries = receipt["artifacts"]
    require(isinstance(entries, list) and len(entries) == len(DEVICES)
            and {e["device"] for e in entries} == set(DEVICES), "Missing/duplicate device receipt")
    ids = set()
    for e in entries:
        profile, _, prefix, _ = DEVICES[e["device"]]
        require(e["profile"] == profile and e["name"] == f"{prefix}-{receipt['runId']}"
                and all(positive(e.get(k)) for k in ("id", "size", "jobId", "jobAttempt"))
                and e["size"] <= MAX_ZIP and e["jobAttempt"] <= receipt["runAttempt"]
                and DIGEST.fullmatch(e["digest"]) and e["id"] not in ids
                and (not need_manifest_hash or re.fullmatch(r"[a-f0-9]{64}", e["manifestSha256"])),
                "Invalid native device receipt")
        ids.add(e["id"])


def verified_widget_inputs(root: Path, source: str):
    """Return original PNGs with normalized identity/provenance for the atlas.

    This offline check binds every file to the saved pinned receipt. Trust the
    receipt only after gather_receipt against GitHub in the same workflow.
    """
    root = root.resolve(strict=True)
    receipt = parse_json((root / "native-receipt.json").read_bytes())
    validate_receipt(receipt, source)
    captures = []
    seen = set()
    for entry in receipt["artifacts"]:
        device = verify_files(root, entry)
        require(digest_file(device / "manifest.json") == entry["manifestSha256"],
                "Wrong native manifest digest")
        m = verified_manifest(device, source)
        for supplemental, rows in ((False, m["captures"]), (True, m["supplemental"])):
            for row in rows:
                capture = row["id"]
                kind = row["kind"]
                path = device / (row["png"] if supplemental else capture + ".png")
                key = (entry["profile"], capture)
                require(key not in seen and path.is_file() and path.is_relative_to(device),
                        "Duplicate or missing normalized native capture")
                seen.add(key)
                captures.append(dict(profile=entry["profile"], device=entry["device"],
                                     kind="configuration" if supplemental else kind, widgetKind=kind,
                                     family=row["family"], captureId=capture, renderer=row["renderer"],
                                     width=row["pixels"][0], height=row["pixels"][1], sha256=row["sha256"],
                                     fixture=row["fixture"], textScale=row.get("textScale", "normal"),
                                     renderMode=row.get("renderMode", "full"), settings=row.get("settings", {}),
                                     path=path))
    return captures, receipt


def materialize(root: Path, receipt, download):
    """Fetch exact IDs and assemble a new verified cache; never merge caches."""
    validate_receipt(receipt, receipt["sourceRevision"], need_manifest_hash=False)
    require(not root.exists() and not root.is_symlink(), "Native output directory already exists")
    root.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".native-", dir=root.parent) as tmp:
        staging = Path(tmp) / "evidence"
        archives = staging / "archives"
        archives.mkdir(parents=True)
        for entry in receipt["artifacts"]:
            archive = archives / f"{entry['id']}.zip"
            download(entry["id"], archive)
            extract(archive, staging, entry)
            dev = staging / entry["device"]
            verified_manifest(dev, receipt["sourceRevision"])
            entry["manifestSha256"] = digest_file(dev / "manifest.json")
        validate_receipt(receipt, receipt["sourceRevision"])
        (staging / "native-receipt.json").write_text(json.dumps(receipt, sort_keys=True, indent=2) + "\n")
        staging.rename(root)


def require_source_contract(source):
    """A later atlas tool must not reinterpret a different acceptance contract."""
    require(SHA.fullmatch(source), "Invalid full source revision")
    paths = ["scripts/acceptance", "test/fixtures/widgets/v2"]
    subprocess.run(["git", "diff", "--quiet", source, "--", *paths], cwd=PROJECT, check=True)
    require(not subprocess.check_output(["git", "ls-files", "--others", "--exclude-standard",
                                        "--", *paths], cwd=PROJECT),
            "Untracked files in acceptance verifier or fixtures")


def gh_client(repo):
    def cmd(route):
        return ["gh", "api", "--method", "GET", f"repos/{repo}/{route}"]
    def get(route):
        return parse_json(subprocess.check_output(cmd(route)))
    def download(artifact_id, path):
        with path.open("xb") as file:
            subprocess.run(cmd(f"actions/artifacts/{artifact_id}/zip"), stdout=file, check=True)
    return get, download


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repository", required=True)
    parser.add_argument("--run-id", type=int, required=True)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--source", required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--verify-only", action="store_true")
    args = parser.parse_args()
    require_source_contract(args.source)
    get, download = gh_client(args.repository)
    fresh = gather_receipt(get, args.repository, args.run_id, args.tag, args.source)
    if args.verify_only:
        saved = parse_json((args.out / "native-receipt.json").read_bytes())
        validate_receipt(saved, args.source)
        # Manifest hash is a local derivative of already authenticated bytes.
        # Authenticate the pin before opening any locally cached archive/image.
        compare = {**saved, "artifacts": [
            {k: v for k, v in e.items() if k != "manifestSha256"} for e in saved["artifacts"]
        ]}
        require(compare == fresh, "Saved native receipt differs from authenticated GitHub metadata")
        captures, verified = verified_widget_inputs(args.out, args.source)
        require(verified == saved, "Native receipt changed during verification")
        print(f"Verified {len(captures)} original native captures")
    else:
        materialize(args.out, fresh, download)
        print(f"Verified and pinned {len(DEVICES)} native device artifacts")


if __name__ == "__main__":
    main()
