"""Native receipt/record checks and independent current-only atlas validation."""
from __future__ import annotations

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
from app_release import api

ROOT = "00000000-0000-0000-0000-000000000000"
APPLE = {"iPhone", "iPad"}
WIDGET_PROFILES = APPLE | {"pixel_6", "pixel_tablet"}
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


def verify_current_archive(target, manifest, app_rows, widget_rows, *, base, base_sha, tag, page_count, expected_profiles, widget_pages=2):
    from penpot_records import inspect_template
    old_manifest,old_meta,prefix,metadata=inspect_template(base,base_sha)
    require(manifest.get("basePages")==0 and manifest.get("schema")=="journal-penpot-app-widget-current-v1",
            "Only current-only capture manifest accepted")
    expected = {**app_rows, **widget_rows}
    require(len(expected) == len(app_rows) + len(widget_rows), "Ambiguous app/widget profile identity")
    actual = {(row["profile"], row["path"]): (row["sha256"], row["width"], row["height"])
              for row in manifest.get("images", [])}
    require(actual == expected and len(manifest["images"]) == len(actual),
            "Capture manifest missing, duplicating or altering original PNG identity")
    with zipfile.ZipFile(target) as new:
        new_names=safe_records(new)
        require(new.testzip() is None,"Corrupt archive")
        new_manifest=json.loads(new.read("manifest.json"))
        name=new_manifest["files"][0]["name"]
        require(tag.removeprefix("v") in name,"Current atlas title missing")
        new_manifest["files"][0]["name"]=old_manifest["files"][0]["name"]
        require(new_manifest==old_manifest,"Current format manifest changed")
        new_meta=json.loads(new.read(metadata))
        require(new_meta["name"]==name,"Atlas metadata title mismatch")
        new_meta["name"]=old_meta["name"]
        require(new_meta==old_meta,"Current format file metadata changed")
        pages=page_records(new,prefix)
        require(len(pages)==page_count and sorted(p["index"] for p in pages.values())==list(range(page_count)),
                "Wrong current page inventory")
        fresh={pg["id"]:(path,pg) for path,pg in pages.items()}
        require(len(fresh)==page_count,"Duplicate current page ID")
        declared = {pg["id"]: pg for pg in manifest["pages"]}
        require(len(manifest["pages"]) == len(declared) == page_count and set(declared) == set(fresh),
                "Manifest current page inventory mismatch")
        seen_by_profile = Counter()
        new_records = set()
        page_shapes = {}
        for pg, (path, meta) in fresh.items():
            uuid.UUID(pg)
            require(path == prefix + f"pages/{pg}.json" and tag.removeprefix("v").rsplit("-", 1)[-1] in meta["name"]
                    and all(declared[pg].get(k) == v for k,v in meta.items()), "New page metadata mismatch")
            if meta["index"] >= 1 + widget_pages:
                seen_by_profile[declared[pg].get("profile")] += 1
            shapes, records = shape_records(new, new_names, path)
            verify_shapes(shapes, pg)
            new_records |= records | {path}
            page_shapes[pg] = shapes
        require(seen_by_profile == (expected_profiles),
                "Incomplete current app page groups")
        # Every current PNG must be bound to the exact declared shape, frame,
        # media metadata and object bytes, not merely present somewhere in ZIP.
        image_refs, media_refs, object_digests = set(), set(), {}
        page_counts = Counter()
        for row in manifest["images"]:
            profile, pg, sid, fid, mid, oid = (row[k] for k in ("profile", "pageId", "imageId", "frameId", "mediaId", "objectId"))
            require(pg in fresh, "Current image placed outside declared pages")
            location = fresh[pg][1]["index"]
            if profile in WIDGET_PROFILES:
                require(location == (1 if profile in APPLE else 2), "Misplaced current widget image")
            else:
                require(location >= 1 + widget_pages and declared[pg].get("profile") == profile, "Misplaced current app image")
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
                    and media.get("createdAt") == manifest["identity"]["releasePublishedAt"]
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
        require(new_names == {"manifest.json",metadata} | new_records and not ({"manifest.json",metadata} & new_records),
                "Unexpected current ZIP record or collision with metadata")
        require(manifest.get("newMediaCount") == len(media_refs) and manifest.get("newObjectCount") == len(object_digests),
                "Current media/object counts mismatch")
        return len(pages)
