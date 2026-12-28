"""Pin the published beta.25 evidence and independently verify the complete Penpot atlas.

Only immutable, full successful native evidence is accepted. The previous atlas is
historical data: only its file title and deterministic page indices may change.
"""
from __future__ import annotations

import argparse
from collections import Counter
import hashlib
import json
import math
import os
from pathlib import Path, PurePosixPath
import re
import stat
import struct
import subprocess
import sys
import uuid
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "screenshots"))
from app_release import identify, recipe_digest, release_key, api
from app_capture import DIRS

TAG = "v1.1.1-beta.25"
SOURCE = "4dc82aeb8f6093a1ca9723e4e8eeb98a04eed126"
BASE = Path("docs/designs/penpot/Journal-1.1.1-beta.22.penpot")
BASE_SHA = "3fc10d4d19bdc01651044dd630d438d23636a8dbcaa98f1bd28627814041e48a"
BASE_SIZE = 557579949
BASE_PAGES = 57
NEW_PAGES = 19
NEW = "Journal-1.1.1-beta.25"
ROOT = "00000000-0000-0000-0000-000000000000"
WIDGET_RUN = 52191178118
WIDGET_ATTEMPT = 5
# The public release completed after independent infrastructure retries. Full,
# successful native artifacts are named by the original run ID, not attempt.
WIDGET_ARTIFACTS = {
    "iPhone": (18014037054, "widget-v2-ios-render-iPhone-52191178118", 14829188,
               "ed27b0aaec3112d7f514eed651733e7fabc5ed8bf0fa0a86f384b94740addbe9", "native / apple (iPhone)"),
    "iPad": (18011454274, "widget-v2-ios-render-iPad-52191178118", 16431343,
             "b3eb8b379a49eb1e0ba99108e3462134eb6298b33df420d95a33e4521f92ab88", "native / apple (iPad)"),
    "pixel_6": (18008263187, "widget-v2-android-pixel_6-52191178118", 27213836,
                "a1c01395812e073fd8bcde3d30a33c73ad2b67d0383a232e12a4f27f1e2385e6", "native / android (pixel_6)"),
    "pixel_tablet": (18012350177, "widget-v2-android-pixel_tablet-52191178118", 19851086,
                     "3590e58e19cf0b1a0c5db6a6628745b444601df9e01c3238b6e2f2a2e35f891d", "native / android (pixel_tablet)"),
}
RELEASE_ASSETS = {
    f"Journal-{TAG}-android.apk": "sha256:f3d58c1838e897d1910df23ab285172300d34ef40b3c2a49131a948aa1c7d182",
    f"Journal-{TAG}-ios.ipa": "sha256:24007df3fcf514b570016725228021037c9ff0220f4d01c30b9bb3d53590565a",
}
APPLE = {"iPhone", "iPad"}
SHA40 = re.compile(r"[a-f0-9]{40}")
SHA64 = re.compile(r"[a-f0-9]{64}")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def git(*args, cwd=None):
    return subprocess.check_output(["git", *args], cwd=cwd, text=True).strip()


def raw(ref, path):
    return json.loads(git("show", f"{ref}:{path}"))


def dump(path, body):
    path.write_text(json.dumps(body, ensure_ascii=False, sort_keys=True, indent=2, allow_nan=False) + "\n")


def hash_file(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def release_receipt(source, meta):
    release = api(f"releases/tags/{TAG}")
    assets = sorted((dict(name=a["name"], digest=a["digest"], size=a["size"])
                     for a in release["assets"]), key=lambda x: x["name"])
    require(source == SOURCE and meta["sha"] == source and meta["tag"] == TAG
            and meta["channel"] == "beta" and release["id"] == meta["release_id"]
            and release["tag_name"] == TAG and release["prerelease"] is True
            and release["draft"] is False and release["published_at"],
            "Not the exact published beta.25")
    require({a["name"]: a["digest"] for a in assets} == meta["assets"] == RELEASE_ASSETS
            and len(assets) == 2 and all(type(a["size"]) is int and a["size"] > 0 for a in assets)
            and all(a["state"] == "uploaded" for a in release["assets"]),
            "Release assets must be exactly the original APK and IPA")
    return {
        "schema": "journal-published-release-v1", "tag": TAG,
        "sourceRevision": source, "releaseId": meta["release_id"],
        "publishedAt": release["published_at"], "assets": assets,
        "releaseURL": release["html_url"],
    }


def successful_job(jobs, name, required_steps):
    matching = [job for job in jobs if job["name"] == name]
    require(len(matching) == 1, f"Missing or duplicate latest job: {name}")
    job = matching[0]
    require(job.get("status") == "completed" and job.get("conclusion") == "success"
            and type(job.get("id")) is int and job["id"] > 0, f"Unsuccessful job: {name}")
    steps = job.get("steps") or []
    for step in required_steps:
        matched = [item for item in steps if item["name"] == step]
        require(len(matched) == 1 and matched[0].get("conclusion") == "success",
                f"Required step not proven: {name} / {step}")
    return job["id"]


def widget_receipts(source):
    require(str(WIDGET_RUN) == os.environ.get("WIDGET_RUN", str(WIDGET_RUN)) and source == SOURCE,
            "Wrong native evidence run or source")
    run = api(f"actions/runs/{WIDGET_RUN}")
    require(run.get("id") == WIDGET_RUN and run.get("run_attempt") == WIDGET_ATTEMPT
            and run.get("name") == "Release" and run.get("path") == ".github/workflows/release.yml"
            and run.get("head_sha") == source and run.get("head_branch") == "main"
            and run.get("status") == "completed" and run.get("conclusion") == "success",
            "Exact release workflow is not successfully complete")
    jobs = api(f"actions/runs/{WIDGET_RUN}/jobs?filter=latest&per_page=100")
    require(jobs.get("total_count") == len(jobs.get("jobs", [])), "Incomplete latest-job list")
    jobs = jobs["jobs"]
    successful_job(jobs, "Подтвердить обязательные проверки", ("Не считать пропуск успешной проверкой",))
    successful_job(jobs, "Публикация релиза", ("Контрольные суммы", "Создать релиз и приложить файлы"))
    receipts = {}
    for device, (artifact_id, name, size, sha, job_name) in WIDGET_ARTIFACTS.items():
        required_steps = (("Render entire native family and state matrix",
                           "Verify every planned image and record exact source", "Preserve full verified native matrix")
                          if device in APPLE else ("Verify every Android matrix image and record exact source",
                                                  "Preserve full verified Android matrix"))
        job_id = successful_job(jobs, job_name, required_steps)
        artifact = api(f"actions/artifacts/{artifact_id}")
        workflow = artifact.get("workflow_run") or {}
        require(artifact.get("id") == artifact_id and artifact.get("name") == name
                and artifact.get("digest") == "sha256:" + sha and artifact.get("size_in_bytes") == size
                and artifact.get("expired") is False and workflow.get("id") == WIDGET_RUN
                and workflow.get("head_sha") == source and workflow.get("head_branch") == "main",
                f"Missing, expired, partial or altered native artifact: {device}")
        receipts[device] = dict(id=artifact_id, name=name, digest="sha256:" + sha,
                                size=size, run=WIDGET_RUN, jobId=job_id)
    return {"id": WIDGET_RUN, "runAttempt": run["run_attempt"], "url": run["html_url"],
            "headSha": source}, receipts


def plan():
    source, gallery, key = [os.environ[k] for k in ("SOURCE_SHA", "GALLERY_SHA", "GALLERY_KEY")]
    require(source == SOURCE and SHA40.fullmatch(gallery) and SHA64.fullmatch(key),
            "Invalid exact release, gallery revision or archive key")
    meta = identify("beta", TAG, source)
    publication = release_receipt(source, meta)
    archive_path = f"app-screens/releases/{TAG}/{key}"
    index = raw(gallery, f"app-screens/index/{key}.json")
    active = raw(gallery, "app-screens/channels/beta.json")
    record = index["release"]
    require(record["tag"] == TAG and record["source"] == source and record["key"] == key
            and record["channel"] == "beta" and index["published"] == meta,
            "Archive is not from the exact published beta.25")
    require(active["path"] == archive_path and active["tree"] == index["tree"]
            and active["published"] == meta and active["release"] == record,
            "Gallery is not the active verified beta archive at the pinned commit")
    require(git("rev-parse", f"{gallery}:{archive_path}") == index["tree"] and
            git("rev-parse", f"{gallery}:pack/beta") == active["galleryTree"],
            "Archive or gallery tree mismatch")
    recipe = record["recipe"]
    require(SHA40.fullmatch(recipe) and recipe_digest(Path.cwd(), recipe) == record["digest"] and
            release_key(meta, record["digest"], record["runner"]) == key, "Gallery recipe digest mismatch")
    require(git("show", f"{source}:scripts/screenshots/landscape-layout.txt") == "landscape-v1",
            "Complete wide native gallery required")
    run, artifacts = widget_receipts(source)
    return {**index, "path": archive_path, "galleryCommit": gallery,
            "publication": publication, "widgetSourceRevision": source,
            "widgetRun": run, "widgetArtifacts": artifacts}


def exact_checkout(path, sha):
    require(SHA40.fullmatch(sha) and git("rev-parse", "HEAD", cwd=path) == sha,
            f"Wrong exact checkout: {path}")
    require(not git("status", "--porcelain", "--untracked-files=no", cwd=path),
            f"Tracked checkout changes: {path}")


def png_dimensions(path):
    with path.open("rb") as stream:
        header = stream.read(24)
    require(len(header) == 24 and header[:16] == bytes.fromhex("89504e470d0a1a0a0000000d49484452"),
            f"Invalid PNG header: {path}")
    w, h = struct.unpack(">II", header[16:])
    require(w > 0 and h > 0, f"Invalid PNG dimensions: {path}")
    return w, h


def safe_image(root, rel):
    path = PurePosixPath(rel)
    require(not path.is_absolute() and path.parts and path.as_posix() == rel
            and ".." not in path.parts and "\\" not in rel and path.suffix == ".png",
            f"Unsafe relative PNG path: {rel}")
    candidate = root.joinpath(*path.parts)
    current = root
    require(not current.is_symlink() and current.is_dir(), f"Unsafe image root: {root}")
    for part in path.parts:
        current = current / part
        require(not current.is_symlink(), f"Symlink in original PNG path: {rel}")
    require(candidate.is_file(), f"Missing original PNG: {candidate}")
    return candidate


def original_inventory(data, originals, app, recipe_root):
    source = data["publication"]["sourceRevision"]
    recipe = data["release"]["recipe"]
    key = data["release"]["key"]
    require(source == SOURCE and data["publication"]["tag"] == TAG,
            "Wrong release source in plan")
    exact_checkout(app, source)
    exact_checkout(recipe_root, recipe)
    # Use the recipe archived with these original screenshots, never the moving
    # current verifier implementation. This checks exact expected route set,
    # profiles, theme pairs, evidence ledgers, file set and raw PNG hashes.
    subprocess.run([sys.executable, str(recipe_root / "scripts/screenshots/app_capture.py"),
                    "complete", "--root", str(originals), "--app", str(app), "--wide",
                    "--tag", TAG, "--source", source, "--recipe", recipe, "--key", key],
                   cwd=recipe_root, check=True)
    rows = {}
    receipts = {}
    for profile, prefix in DIRS.items():
        folder = originals / prefix
        capture = json.loads((folder / "capture.json").read_text())
        images = {rel: sha for rel, sha in capture["files"].items() if rel.endswith(".png")}
        require(images and len(images) == capture["sceneCount"], f"Incomplete profile: {profile}")
        for rel, sha in images.items():
            path = safe_image(folder, rel)
            require(SHA64.fullmatch(sha) and hash_file(path) == sha, f"Changed native PNG: {path}")
            rows[(profile, rel)] = (sha, *png_dimensions(path))
        receipts[profile] = {"captureSHA256": hash_file(folder / "capture.json"),
                             "proofSHA256": hash_file(folder / "proof.json"),
                             "deviceSHA256": hash_file(folder / "device.json"),
                             "sceneCount": len(images), "directory": prefix}
    require(len(rows) == len(list(originals.rglob("*.png"))), "Unexpected native app PNG outside profiles")
    return rows, receipts


def widget_inventory(data, widgets, app):
    from penpot_beta25_widgets import load_widgets
    source = data["publication"]["sourceRevision"]
    require(data["widgetSourceRevision"] == source == SOURCE
            and data["widgetRun"]["id"] == WIDGET_RUN and data["widgetRun"]["headSha"] == source
            and data["widgetRun"]["runAttempt"] == WIDGET_ATTEMPT
            and set(data["widgetArtifacts"]) == set(WIDGET_ARTIFACTS), "Wrong native widget proof plan")
    for profile, (artifact_id, name, size, sha, _) in WIDGET_ARTIFACTS.items():
        pinned = data["widgetArtifacts"][profile]
        require(pinned["id"] == artifact_id and pinned["name"] == name and pinned["size"] == size
                and pinned["digest"] == "sha256:" + sha and pinned["run"] == WIDGET_RUN
                and type(pinned["jobId"]) is int and pinned["jobId"] > 0,
                f"Unexpected widget artifact: {profile}")
    # Loader replays the release-native oracle against the original inputs and
    # compares its entire re-generated manifest; independently re-read images.
    loaded, receipts = load_widgets(widgets, source, app=app)
    rows = {}
    require(set(receipts) == set(WIDGET_ARTIFACTS), "Incomplete widget receipt devices")
    for row in loaded:
        profile, rel, sha = row["profile"], row["path"], row["sha256"]
        require(profile in WIDGET_ARTIFACTS and SHA64.fullmatch(sha), "Unexpected widget image identity")
        path = safe_image(widgets / profile, rel)
        params = (sha, *png_dimensions(path))
        require(hash_file(path) == sha and params == (sha, row["width"], row["height"]),
                f"Changed widget PNG: {path}")
        require((profile, rel) not in rows, f"Duplicate widget image: {profile}/{rel}")
        rows[(profile, rel)] = params
    require({profile for profile, _ in rows} == set(WIDGET_ARTIFACTS), "Missing widget device images")
    return rows, receipts


def safe_records(archive):
    names = archive.namelist()
    require(len(names) == len(set(names)), "Duplicate ZIP record")
    for entry in archive.infolist():
        name = entry.filename
        path = PurePosixPath(name)
        require(not path.is_absolute() and ".." not in path.parts and "\\" not in name
                and not stat.S_ISLNK(entry.external_attr >> 16), f"Unsafe ZIP record: {name}")
    return set(names)


def page_records(archive, prefix):
    return {name: json.loads(archive.read(name)) for name in archive.namelist()
            if name.startswith(prefix + "pages/") and name.count("/") == 3 and name.endswith(".json")}


def shape_records(archive, names, page_path):
    prefix = page_path.removesuffix(".json") + "/"
    shapes = {}
    for name in names:
        if name.startswith(prefix):
            suffix = name.removeprefix(prefix)
            require("/" not in suffix and suffix.endswith(".json"), f"Unexpected shape record: {name}")
            shape_id = suffix.removesuffix(".json")
            value = json.loads(archive.read(name))
            require(value.get("id") == shape_id, f"Shape ID does not match path: {name}")
            shapes[shape_id] = value
    return shapes, {prefix + shape + ".json" for shape in shapes}


def same_geometry(actual, expected):
    return all(isinstance(a, (float, int)) and not isinstance(a, bool) and math.isfinite(a)
               and isinstance(e, (float, int)) and not isinstance(e, bool) and math.isfinite(e)
               and math.isclose(a, e, rel_tol=1e-10, abs_tol=1e-6) for a, e in zip(actual, expected))


def verify_shapes(shapes, page_id):
    require(ROOT in shapes, f"Missing root: {page_id}")
    reached, pending = {ROOT}, [ROOT]
    while pending:
        parent_id = pending.pop()
        parent = shapes[parent_id]
        require(parent.get("pageId") == page_id, f"Wrong shape page: {parent_id}")
        geom = [parent.get(k) for k in ("x", "y", "width", "height")]
        require(same_geometry(geom, geom) and geom[2] > 0 and geom[3] > 0,
                f"Invalid geometry: {parent_id}")
        for sid in parent.get("shapes", []):
            require(sid in shapes and sid not in reached, f"Duplicate, missing or cyclic child: {sid}")
            child = shapes[sid]
            require(child.get("parentId") == parent_id and child.get("frameId") == parent_id,
                    f"Wrong child parent or frame: {sid}")
            bounds = [child.get(k) for k in ("x", "y", "width", "height")]
            require(same_geometry(bounds, bounds), f"Invalid child geometry: {sid}")
            if parent_id != ROOT:
                x, y, w, h = bounds
                px, py, pw, ph = geom
                require(x >= px - 1e-6 and y >= py - 1e-6 and x+w <= px+pw+1e-6 and y+h <= py+ph+1e-6,
                        f"Child outside its containing frame: {sid}")
            reached.add(sid)
            pending.append(sid)
    require(set(shapes) == reached, f"Orphan shapes: {page_id}")


def verify_archive(target, manifest, app_rows, widget_rows):
    require(hash_file(BASE) == BASE_SHA and BASE.stat().st_size == BASE_SIZE,
            "Base archive digest mismatch")
    expected = {**app_rows, **widget_rows}
    require(len(expected) == len(app_rows) + len(widget_rows), "Ambiguous app/widget profile identity")
    actual = {(row["profile"], row["path"]): (row["sha256"], row["width"], row["height"])
              for row in manifest.get("images", [])}
    require(actual == expected and len(manifest["images"]) == len(actual),
            "Capture manifest missing, duplicating or altering original PNG identity")
    with zipfile.ZipFile(BASE) as old, zipfile.ZipFile(target) as new:
        old_names, new_names = safe_records(old), safe_records(new)
        require(new.testzip() is None, "Corrupt archive")
        require(old_names <= new_names, "Historical entry removed")
        old_manifest = json.loads(old.read("manifest.json"))
        new_manifest = json.loads(new.read("manifest.json"))
        file_id = old_manifest["files"][0]["id"]
        uuid.UUID(file_id)
        metadata = f"files/{file_id}.json"
        prefix = f"files/{file_id}/"
        name = new_manifest["files"][0]["name"]
        require("1.1.1-beta.25" in name, "Current atlas title missing")
        new_manifest["files"][0]["name"] = old_manifest["files"][0]["name"]
        require(new_manifest == old_manifest, "Historical manifest structure changed")
        old_meta, new_meta = json.loads(old.read(metadata)), json.loads(new.read(metadata))
        require(new_meta["name"] == name, "Atlas metadata title mismatch")
        new_meta["name"] = old_meta["name"]
        require(new_meta == old_meta, "Historical file metadata changed")
        old_pages, pages = page_records(old, prefix), page_records(new, prefix)
        require(len(old_pages) == BASE_PAGES and sorted(p["index"] for p in old_pages.values()) == list(range(BASE_PAGES)),
                "Wrong base page inventory")
        for entry in old_names:
            if entry in ("manifest.json", metadata):
                continue
            if entry in old_pages:
                before = dict(old_pages[entry]); before["index"] += NEW_PAGES
                require(before == pages[entry], f"Historical page changed beyond index shift: {entry}")
                continue
            with old.open(entry) as before, new.open(entry) as after:
                require(hashlib.file_digest(before, "sha256").digest() == hashlib.file_digest(after, "sha256").digest(),
                        f"Historical entry changed: {entry}")
        require(len(pages) == BASE_PAGES + NEW_PAGES and sorted(p["index"] for p in pages.values()) == list(range(BASE_PAGES + NEW_PAGES)),
                "Expected 57 historical, one index, two current widget and 16 current app pages")
        fresh = {pg["id"]: (path, pg) for path, pg in pages.items() if path not in old_pages}
        require(len(fresh) == NEW_PAGES and sorted(p[1]["index"] for p in fresh.values()) == list(range(NEW_PAGES)),
                "Current pages not first in atlas")
        declared = {pg["id"]: pg for pg in manifest["pages"]}
        require(len(manifest["pages"]) == len(declared) == NEW_PAGES and set(declared) == set(fresh),
                "Manifest current page inventory mismatch")
        seen_by_profile = Counter()
        new_records = set()
        page_shapes = {}
        for pg, (path, meta) in fresh.items():
            uuid.UUID(pg)
            require(path == prefix + f"pages/{pg}.json" and "beta.25" in meta["name"]
                    and all(declared[pg].get(k) == v for k,v in meta.items()), "New page metadata mismatch")
            if meta["index"] >= 3:
                seen_by_profile[declared[pg].get("profile")] += 1
            shapes, records = shape_records(new, new_names, path)
            verify_shapes(shapes, pg)
            new_records |= records | {path}
            page_shapes[pg] = shapes
        require(seen_by_profile == Counter(portrait=6, android=6, iphone=1, ipad=1, pixel=1, tablet=1),
                "Incomplete current app page groups")
        # Every current PNG must be bound to the exact declared shape, frame,
        # media metadata and object bytes, not merely present somewhere in ZIP.
        image_refs, media_refs, object_digests = set(), set(), {}
        page_counts = Counter()
        for row in manifest["images"]:
            profile, pg, sid, fid, mid, oid = (row[k] for k in ("profile", "pageId", "imageId", "frameId", "mediaId", "objectId"))
            require(pg in fresh, "Current image placed on historical page")
            location = fresh[pg][1]["index"]
            if profile in WIDGET_ARTIFACTS:
                require(location == (1 if profile in APPLE else 2), "Misplaced current widget image")
            else:
                require(location >= 3 and declared[pg].get("profile") == profile, "Misplaced current app image")
            require(sid not in image_refs and mid not in media_refs, "Duplicate current image or media identity")
            image_refs.add(sid); media_refs.add(mid); page_counts[pg] += 1
            for uid in (sid, fid, mid, oid):
                uuid.UUID(uid)
            shapes = page_shapes[pg]
            require(sid in shapes and fid in shapes, "Missing image shape or frame")
            shape, frame = shapes[sid], shapes[fid]
            require(shape.get("type") == "rect" and frame.get("type") == "frame"
                    and shape.get("frameId") == shape.get("parentId") == fid,
                    "Image frame/shape binding mismatch")
            coords = [shape.get(k) for k in ("x", "y", "width", "height")]
            specified = [row.get(k) for k in ("x", "y", "frameWidth", "frameHeight")]
            dim = (row["width"], row["height"])
            require(same_geometry(coords, specified) and math.isclose(coords[2] / coords[3], dim[0]/dim[1], rel_tol=1e-9),
                    "Image position, extent or aspect ratio mismatch")
            fills = shape.get("fills") or []
            require(len(fills) == 1 and isinstance(fills[0].get("fillImage"), dict), "Missing raster fill")
            fill = fills[0]["fillImage"]
            media_path, object_path, png_path = prefix + f"media/{mid}.json", f"objects/{oid}.json", f"objects/{oid}.png"
            require({media_path, object_path, png_path} <= new_names, "Missing image media/object records")
            media, obj = json.loads(new.read(media_path)), json.loads(new.read(object_path))
            require(fill.get("id") == mid and fill.get("keepAspectRatio") is True
                    and fill.get("mtype") == "image/png" and (fill.get("width"), fill.get("height")) == dim
                    and media.get("id") == mid and media.get("mediaId") == oid and media.get("mtype") == "image/png"
                    and (media.get("width"), media.get("height")) == dim and obj.get("id") == oid
                    and obj.get("contentType") == "image/png" and obj.get("size") == new.getinfo(png_path).file_size,
                    "Image/media/object binding mismatch")
            if oid not in object_digests:
                with new.open(png_path) as stream:
                    object_digests[oid] = hashlib.file_digest(stream, "sha256").hexdigest()
            require(object_digests[oid] == row["sha256"], "Original PNG bytes changed in archive")
            new_records |= {media_path, object_path, png_path}
        used_rasters = {sid for shapes in page_shapes.values() for sid, value in shapes.items()
                        if any("fillImage" in fill for fill in value.get("fills", []))}
        require(used_rasters == image_refs, "Undeclared or missing current raster shapes")
        for pg, declared_page in declared.items():
            require(declared_page.get("sceneCount") == page_counts[pg], "Current page capture count mismatch")
        require(new_names == old_names | new_records and not (old_names & new_records),
                "Unexpected new ZIP record or collision with history")
        require(manifest.get("newMediaCount") == len(media_refs) and manifest.get("newObjectCount") == len(object_digests),
                "Current media/object counts mismatch")
        return len(pages)


def verify(plan_file, out, originals, widgets, app, recipe_root):
    data = json.loads(plan_file.read_text())
    target = out / (NEW + ".penpot")
    captures = out / (NEW + "-captures.json")
    manifest = json.loads(captures.read_text())
    require(manifest.get("schema") == "journal-penpot-app-widget-append-v2",
            "Unsupported atlas capture manifest schema")
    require(manifest.get("identity") == {"tag": TAG, "source": data["publication"]["sourceRevision"],
                                        "recipe": data["release"]["recipe"], "releaseKey": data["release"]["key"]},
            "Capture manifest release identity mismatch")
    app_rows, app_proofs = original_inventory(data, originals, app, recipe_root)
    widget_rows, widget_proofs = widget_inventory(data, widgets, app)
    require(manifest.get("receipts") == app_proofs and manifest.get("widgetReceipts") == widget_proofs,
            "Capture manifest proof digests differ from independent inventory")
    pages = verify_archive(target, manifest, app_rows, widget_rows)
    digest = hash_file(target)
    require(manifest.get("nativeImageCount") == len(app_rows) and manifest.get("widgetImageCount") == len(widget_rows)
            and manifest.get("newPages") == NEW_PAGES and manifest.get("basePages") == BASE_PAGES
            and manifest.get("baseSHA256") == BASE_SHA and manifest.get("outputSHA256") == digest
            and manifest.get("outputBytes") == target.stat().st_size,
            "Capture manifest counts or archive digest mismatch")
    summary = {"archiveSha256": digest, "archiveBytes": target.stat().st_size,
               "capturesSha256": hash_file(captures), "originalFrames": len(app_rows), "widgetFrames": len(widget_rows),
               "uniqueOriginalPng": len({entry[0] for entry in app_rows.values()}),
               "uniqueWidgetPng": len({entry[0] for entry in widget_rows.values()}),
               "pages": pages, "release": data["publication"], "gallery": data}
    dump(out / (NEW + "-release.json"), summary)
    print(json.dumps(summary, ensure_ascii=False, indent=2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    verbs = parser.add_subparsers(dest="verb", required=True)
    for verb in ("plan", "recheck", "verify", "stage"):
        command = verbs.add_parser(verb)
        command.add_argument("plan", type=Path)
        if verb in ("verify", "stage"):
            command.add_argument("out", type=Path)
        if verb == "verify":
            command.add_argument("originals", type=Path)
            command.add_argument("widgets", type=Path)
            command.add_argument("--app", type=Path, required=True)
            command.add_argument("--recipe-root", type=Path, required=True)
    args = parser.parse_args()
    if args.verb == "plan":
        dump(args.plan, plan())
    elif args.verb == "verify":
        verify(args.plan, args.out, args.originals.resolve(), args.widgets.resolve(),
               args.app.resolve(), args.recipe_root.resolve())
    elif args.verb == "stage":
        from penpot_beta25_stage import stage
        stage(args.plan, args.out)
    else:
        require(plan() == json.loads(args.plan.read_text()), "Release/gallery/native proof changed before push")


if __name__ == "__main__":
    main()
