"""One-version gate: exact published beta.24, six verified app profiles,
fresh native widget receipts and an immutable historical atlas.

The build job can create a *new* review branch, never publish directly to main.
No latest-branch checkout is accepted as evidence for the released bits.
"""
from pathlib import Path, PurePosixPath
import hashlib
import json
import math
import os
import re
import shutil
import stat
import subprocess
import sys
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "screenshots"))
from app_release import identify, recipe_digest, release_key, api
from latest import latest
from app_capture import DIRS, SIZES

TAG = "v1.1.1-beta.24"
SOURCE = "3bfee58de33489567ec01407820008125585d172"
NATIVE_RUN = 51951331298
BASE = Path("docs/designs/penpot/Journal-1.1.1-beta.22.penpot")
BASE_SHA = "3fc10d4d19bdc01651044dd630d438d23636a8dbcaa98f1bd28627814041e48a"
BASE_SIZE = 557579949
NEW = "Journal-1.1.1-beta.24"
BASE_PAGES = 57
NEW_PAGES = 19


def require(condition, message):
    if not condition:
        raise ValueError(message)


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def raw(ref, path):
    return json.loads(git("show", f"{ref}:{path}"))


def dump(path, body):
    path.write_text(json.dumps(body, ensure_ascii=False, sort_keys=True, indent=2) + "\n")


def hash_file(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def release_receipt(meta):
    release = api(f"releases/tags/{TAG}")
    assets = sorted((dict(id=a["id"], name=a["name"], digest=a["digest"], size=a["size"])
                     for a in release["assets"]), key=lambda x: x["name"])
    require(release["id"] == meta["release_id"] and release["published_at"] and
            release["prerelease"] and not release["draft"] and release["tag_name"] == TAG and
            {a["name"]: a["digest"] for a in assets} == meta["assets"] and
            len(assets) == 2 and all(a["size"] > 0 for a in assets) and
            len({a["id"] for a in assets}) == 2,
            "Release assets must be exactly the APK and IPA")
    return {
        "schema": "journal-published-release-v1", "tag": TAG,
        "sourceRevision": SOURCE, "releaseId": meta["release_id"],
        "publishedAt": release["published_at"], "assets": assets,
        "releaseURL": release["html_url"],
    }


def plan():
    source, gallery, key = [os.environ[k] for k in ("SOURCE_SHA", "GALLERY_SHA", "GALLERY_KEY")]
    require(source == SOURCE and re.fullmatch(r"[a-f0-9]{40}", gallery)
            and re.fullmatch(r"[a-f0-9]{64}", key), "Invalid exact revision or gallery key")
    require(latest("beta") == TAG, "beta.24 is no longer the current published beta")
    gallery_head = api("git/ref/heads/screenshots")["object"]["sha"]
    require(re.fullmatch(r"[a-f0-9]{40}", gallery_head)
            and git("rev-parse", "refs/remotes/origin/screenshots") == gallery_head,
            "Current screenshots branch was not fetched")
    # Both pinned archive and present channel pointer matter; an older pinned
    # commit by itself could otherwise certify a superseded publication.
    git("merge-base", "--is-ancestor", gallery, gallery_head)
    git("merge-base", "--is-ancestor", SOURCE, "HEAD")
    meta = identify("beta", TAG, SOURCE)
    archive_path = f"app-screens/releases/{TAG}/{key}"
    index_path = f"app-screens/index/{key}.json"
    active_path = "app-screens/channels/beta.json"
    index, active = raw(gallery, index_path), raw(gallery, active_path)
    record = index["release"]
    require(record["tag"] == TAG and record["source"] == SOURCE and record["key"] == key
            and record["channel"] == "beta" and index["published"] == meta,
            "Archive is not from the exact published beta.24")
    require(active["path"] == archive_path and active["tree"] == index["tree"]
            and active["published"] == meta and active["release"] == record,
            "Gallery is not the active verified beta archive at pinned commit")
    require(raw(gallery_head, index_path) == index and raw(gallery_head, active_path) == active,
            "Archive is no longer the active verified beta")
    for sha in {gallery, gallery_head}:
        require(git("rev-parse", f"{sha}:{archive_path}") == index["tree"] and
                git("rev-parse", f"{sha}:pack/beta") == active["galleryTree"],
                "Archive or gallery tree mismatch")
    recipe = record["recipe"]
    require(re.fullmatch(r"[a-f0-9]{40}", recipe), "Invalid capture recipe SHA")
    git("merge-base", "--is-ancestor", recipe, "HEAD")
    require(recipe_digest(Path.cwd(), recipe) == record["digest"] and
            release_key(meta, record["digest"], record["runner"]) == key,
            "Gallery recipe digest mismatch")
    require(git("show", f"{SOURCE}:scripts/screenshots/landscape-layout.txt") == "landscape-v1",
            "Complete wide native gallery required")
    return {**index, "path": archive_path, "galleryCommit": gallery,
            "galleryTree": active["galleryTree"],
            "publication": release_receipt(meta), "nativeRun": NATIVE_RUN}


def archive_inventory(root):
    """The recipe's exact 'complete' command must also succeed independently."""
    expected, receipts = {}, {}
    for profile, prefix in DIRS.items():
        directory = root / prefix
        capture = json.loads((directory / "capture.json").read_text())
        files = {path: digest for path, digest in capture["files"].items() if path.endswith(".png")}
        require(len(files) == capture["sceneCount"] and files,
                f"Invalid app capture inventory: {profile}")
        require({p.relative_to(directory).as_posix() for p in directory.rglob("*.png")} == set(files),
                f"App files differ from receipt: {profile}")
        for path, digest in files.items():
            f = directory / path
            require(not f.is_symlink() and f.is_file() and hash_file(f) == digest,
                    f"App screenshot digest mismatch: {path}")
            expected[("app", profile, path)] = (digest, *SIZES[profile])
        receipts[profile] = {
            "captureSHA256": hash_file(directory / "capture.json"),
            "proofSHA256": hash_file(directory / "proof.json"),
            "deviceSHA256": hash_file(directory / "device.json"),
            "sceneCount": capture["sceneCount"], "directory": prefix,
        }
    require(sum(len(list((root / p).rglob("*.png"))) for p in DIRS.values()) ==
            len(list(root.rglob("*.png"))), "Unexpected app profile")
    return expected, receipts


def widget_inventory(root):
    from penpot_native_receipts import verified_widget_inputs
    captures, receipts = verified_widget_inputs(root, SOURCE)
    require(receipts["sourceRevision"] == SOURCE and receipts["tag"] == TAG and
            receipts["runId"] == NATIVE_RUN and len(receipts["artifacts"]) == 4,
            "Wrong native release or incomplete artifact pins")
    actual, descriptors = {}, {}
    for capture in captures:
        path = Path(capture["path"]).resolve().relative_to(root.resolve()).as_posix()
        key = ("widget", capture["profile"], path)
        require(key not in actual and hash_file(root/path) == capture["sha256"],
                "Widget original identity mismatch")
        actual[key] = (capture["sha256"], capture["width"], capture["height"])
        descriptors[key] = {"scene": capture["captureId"], **{
            name: capture[name] for name in (
                "device", "kind", "widgetKind", "family", "renderer", "fixture",
                "textScale", "renderMode", "settings") if name in capture}}
    return actual, receipts, descriptors


def stable_entries(archive):
    names = archive.namelist()
    require(len(names) == len(set(names)), "Duplicate ZIP entries")
    require(not any(PurePosixPath(n).is_absolute() or "\\" in n or ".." in n.split("/")
                    or stat.S_ISLNK(i.external_attr >> 16)
                    for n, i in zip(names, archive.infolist())), "Unsafe ZIP entries")
    return set(names)


def verify(plan_file, out, originals, native_root):
    data = json.loads(plan_file.read_text())
    target = out / (NEW + ".penpot")
    manifest = json.loads((out / (NEW + "-captures.json")).read_text())
    require(data["publication"]["sourceRevision"] == SOURCE and data["publication"]["tag"] == TAG and
            data["nativeRun"] == NATIVE_RUN, "Plan does not name exact beta.24")
    require(manifest["schema"] == "journal-penpot-app-widget-append-v1",
            "Wrong atlas schema")
    require(manifest["identity"] == {
        "tag": TAG, "source": SOURCE, "recipe": data["release"]["recipe"],
        "releaseKey": data["release"]["key"]}, "Capture manifest release identity mismatch")
    require(hash_file(BASE) == BASE_SHA and BASE.stat().st_size == BASE_SIZE,
            "Base archive digest mismatch")
    app_images, receipts = archive_inventory(originals)
    widget_images, native_receipts, descriptors = widget_inventory(native_root)
    expected = {**app_images, **widget_images}
    require(app_images and widget_images and manifest["receipts"] == receipts and
            manifest["nativeReceipts"] == native_receipts,
            "App/native capture receipts mismatch")
    require(manifest["appImageCount"] == len(app_images) and
            manifest["widgetImageCount"] == len(widget_images) and
            manifest["nativeImageCount"] == len(expected) and
            manifest["newPages"] == NEW_PAGES and manifest["basePages"] == BASE_PAGES and
            manifest["baseSHA256"] == BASE_SHA and
            manifest["outputSHA256"] == hash_file(target) and
            manifest["outputBytes"] == target.stat().st_size,
            "Capture manifest counts or archive digest mismatch")
    images = manifest["images"]
    actual = {(row["evidence"], row["profile"], row["path"]): (
        row["sha256"], row["width"], row["height"]) for row in images}
    require(actual == expected and len(images) == len(actual),
            "Capture manifest missing or duplicating original image digest/path")
    for row in images:
        key = (row["evidence"], row["profile"], row["path"])
        if key in descriptors:
            require(all(row.get(k) == v for k,v in descriptors[key].items()),
                    "Widget renderer/fixture provenance mismatch")
    require(len({i["imageId"] for i in images}) == len(images) and
            len({i["mediaId"] for i in images}) == len(images), "Duplicate image/media binding")
    with zipfile.ZipFile(BASE) as old, zipfile.ZipFile(target) as new:
        old_entries, new_entries = stable_entries(old), stable_entries(new)
        require(new.testzip() is None, "Corrupt archive")
        require(old_entries <= new_entries, "Historical entry removed")
        old_manifest = json.loads(old.read("manifest.json"))
        new_manifest = json.loads(new.read("manifest.json"))
        file_id = old_manifest["files"][0]["id"]
        metadata = f"files/{file_id}.json"
        new_manifest["files"][0]["name"] = old_manifest["files"][0]["name"]
        require(new_manifest == old_manifest, "Historical manifest structure changed")
        old_meta, new_meta = json.loads(old.read(metadata)), json.loads(new.read(metadata))
        new_meta["name"] = old_meta["name"]
        require(new_meta == old_meta, "Historical file metadata changed")
        prefix = f"files/{file_id}/"
        page_prefix = prefix + "pages/"
        for entry in old_entries - {"manifest.json", metadata}:
            # Put current evidence at the front for usability. Only historical
            # page indices are moved; compare the entire remaining object.
            if entry.startswith(page_prefix) and entry.count("/") == 3 and entry.endswith(".json"):
                old_page = json.loads(old.read(entry))
                old_page["index"] += NEW_PAGES
                require(old_page == json.loads(new.read(entry)),
                        f"Historical page changed beyond index shift: {entry}")
                continue
            with old.open(entry) as before, new.open(entry) as after:
                require(hashlib.file_digest(before,"sha256").digest() ==
                        hashlib.file_digest(after,"sha256").digest(), f"Historical entry changed: {entry}")
        page_paths = {n for n in new_entries
                      if n.startswith(page_prefix) and n.count("/") == 3 and n.endswith(".json")}
        pages = [json.loads(new.read(n)) for n in page_paths]
        require(len(pages) == BASE_PAGES + NEW_PAGES and
                sorted(p["index"] for p in pages) == list(range(BASE_PAGES + NEW_PAGES)),
                "Missing, duplicate or reordered page indices")
        current = {p["id"]: p for p in pages if p["index"] < NEW_PAGES}
        recorded = {p["id"]: p for p in manifest["pages"]}
        require(set(current) == set(recorded) and len(manifest["pages"]) == NEW_PAGES,
                "Current page manifest mismatch")
        if not all(recorded[k]["name"] == p["name"] and recorded[k]["index"] == p["index"]
                   for k, p in current.items()):
            raise ValueError("Current page metadata mismatch")
        profiles = [p["profile"] for p in recorded.values()]
        require(profiles.count("index") == 1 and profiles.count("native-ios") == 1 and
                profiles.count("native-android") == 1 and
                set(profiles)-{"index", "native-ios", "native-android"} == set(DIRS),
                "Current app/native page coverage mismatch")
        # Every current page must be traversable from its root; the image
        # records must not merely describe invisible or detached shapes.
        page_shapes = {}
        root = "00000000-0000-0000-0000-000000000000"
        for page in current:
            directory = f"{page_prefix}{page}/"
            shapes = {Path(n).stem: json.loads(new.read(n)) for n in new_entries
                      if n.startswith(directory) and n.endswith(".json")}
            require(root in shapes, "Missing current page root")
            visited, stack = set(), [root]
            while stack:
                sid = stack.pop()
                require(sid in shapes and sid not in visited, "Duplicate or missing page shape")
                shape = shapes[sid]
                require(shape["id"] == sid and shape["pageId"] == page, "Shape identity mismatch")
                visited.add(sid)
                for child in shape.get("shapes", []):
                    require(child in shapes and shapes[child]["parentId"] == sid,
                            "Broken child/parent geometry")
                    stack.append(child)
            require(visited == set(shapes), "Detached current page shape")
            page_shapes[page] = shapes
        # Follow actual Penpot media and shape references, not a bag of PNGs.
        checked = {}
        per_page = {p: 0 for p in current}
        for image in images:
            page, sid, mid, oid = (image[k] for k in ("pageId","imageId","mediaId","objectId"))
            shape_path, media_path, blob_path, png_path = (
                f"{page_prefix}{page}/{sid}.json", f"{prefix}media/{mid}.json",
                f"objects/{oid}.json", f"objects/{oid}.png")
            require(page in current and all(p not in old_entries for p in
                    (shape_path, media_path, blob_path, png_path)), "Original linked to historical entry")
            profile = image["profile"]
            destination_profile = (("native-ios" if profile in ("iphone", "ipad") else "native-android")
                                   if image["evidence"] == "widget" else profile)
            require(recorded[page]["profile"] == destination_profile,
                    "Original on wrong platform/evidence page")
            per_page[page] += 1
            shape = page_shapes[page][sid]
            media, blob = [json.loads(new.read(p)) for p in (media_path, blob_path)]
            parent = page_shapes[page][image["frameId"]]
            fill = shape["fills"][0]["fillImage"]
            dims = (image["width"], image["height"])
            require(shape["id"] == sid and shape["pageId"] == page and
                    shape["parentId"] == image["frameId"] and sid in parent["shapes"] and
                    fill["id"] == mid and media["id"] == mid and media["mediaId"] == oid and
                    (fill["width"], fill["height"]) == dims and
                    (media["width"], media["height"]) == dims and blob["id"] == oid and
                    fill["keepAspectRatio"] and blob["size"] == new.getinfo(png_path).file_size and
                    math.isclose(shape["width"]/shape["height"], dims[0]/dims[1], rel_tol=1e-9),
                    "Broken image/media/geometry binding")
            if oid not in checked:
                with new.open(png_path) as image_file:
                    checked[oid] = hashlib.file_digest(image_file,"sha256").hexdigest()
            require(checked[oid] == image["sha256"], "Original screenshot byte mismatch")
        require(all(count == recorded[p]["sceneCount"] for p,count in per_page.items()),
                "Per-page screenshot counts mismatch")
        require(len(checked) == manifest["newObjectCount"] and len(images) == manifest["newMediaCount"],
                "New media/object counts mismatch")
    summary = {"archiveSha256": hash_file(target), "archiveBytes": target.stat().st_size,
               "capturesSha256": hash_file(out / (NEW + "-captures.json")),
               "appFrames": len(app_images), "widgetFrames": len(widget_images),
               "originalFrames": len(expected), "uniqueOriginalPng": len({v[0] for v in expected.values()}),
               "pages": len(pages), "release": data["publication"], "gallery": data,
               "nativeReceipt": native_receipts}
    dump(out / (NEW + "-release.json"), summary)
    print(json.dumps({k: v for k,v in summary.items() if k not in ("gallery","nativeReceipt")}, ensure_ascii=False))


def replace_text(text, before, after):
    require(text.count(before) == 1, "Expected unique historical catalog heading missing")
    return text.replace(before, after, 1)


def stage(plan_file, out):
    data = json.loads(plan_file.read_text())
    receipt = json.loads((out / (NEW + "-release.json")).read_text())
    require(receipt["gallery"] == data, "Verification receipt mismatch")
    require(hash_file(out / (NEW + ".penpot")) == receipt["archiveSha256"] and
            hash_file(out / (NEW + "-captures.json")) == receipt["capturesSha256"],
            "Output changed after verification")
    folder = BASE.parent
    copies = [(out / (NEW + suffix), folder / (NEW + suffix))
              for suffix in (".penpot", "-captures.json", "-release.json")]
    require(all(src.is_file() and not src.is_symlink() and not dst.exists() and not dst.is_symlink()
                for src,dst in copies), "Never overwrite an existing version")
    links = (f"[Скачать атлас]({NEW}.penpot) · [Кадры и источники]({NEW}-captures.json) · "
             f"[Публикация и проверка]({NEW}-release.json)")
    text = (
        "## Текущий экспорт · 1.1.1-beta.24\n\n"
        f"{links} · [Исходники](https://github.com/{os.environ['GITHUB_REPOSITORY']}/commit/{SOURCE})\n\n"
        f"В атласе {receipt['pages']} страниц. На странице 01 — индекс, 02–17 — новые экраны "
        f"({receipt['appFrames']} оригинальных кадров iOS Simulator / Android Emulator), "
        f"18–19 — нативные виджеты iOS/Android ({receipt['widgetFrames']} кадров "
        "из точной проверки релиза: системные тестовые рендеры/действительные тестовые конфигурации, "
        "не фотографии устройств). Исторические 57 страниц перенесены в 20–76: "
        "изменены только индексы страниц и общее имя файла; все остальные записи сохранены. "
        "Исторические кадры beta.22 не переименованы в beta.23; "
        "полная нативная съёмка beta.23 не была завершена. "
        "Живой импорт в Penpot и физические устройства не проверены.\n\n"
        f"SHA-256: `{receipt['archiveSha256']}`. Размер: {receipt['archiveBytes']} байт.\n\n")
    readme = folder / "README.md"
    catalog = Path("docs/designs/README.md")
    states = folder / "STATES.md"
    handbook = Path("docs/handbook/design/penpot.md")
    edits = {
        readme: replace_text(readme.read_text(), "## Текущий экспорт · 1.1.1-beta.22",
                             text + "## Исторический экспорт · 1.1.1-beta.22"),
        catalog: replace_text(catalog.read_text(),
            "Актуальный атлас: [Journal 1.1.1-beta.22](penpot/Journal-1.1.1-beta.22.penpot) · [кадры и источники](penpot/Journal-1.1.1-beta.22-captures.json).",
            f"Актуальный атлас: [Journal 1.1.1-beta.24](penpot/{NEW}.penpot) · [кадры и источники](penpot/{NEW}-captures.json)."),
        states: replace_text(states.read_text(), "# Состояния Journal · 1.1.1-beta.22",
            f"# Состояния Journal · 1.1.1-beta.24\n\n{links}. Индекс — страница 01; экраны — 02–17; "
            "системные виджеты — 18–19. Номера исторических страниц сдвинуты на 19.\n\n"
            "## Исторические состояния beta.22"),
        handbook: replace_text(handbook.read_text(), "В **1.1.1-beta.22**",
            f"В **1.1.1-beta.24** индекс на странице 01, экраны на 02–17, нативные виджеты на 18–19. "
            f"[Реестр кадров](../../designs/penpot/{NEW}-captures.json) указывает точный источник.\n\nВ **1.1.1-beta.22**"),
    }
    for src,dst in copies:
        # Exclusive destination; never overwrite even if another local actor
        # creates the file after the initial preflight.
        with src.open("rb") as inp, dst.open("xb") as output:
            shutil.copyfileobj(inp, output, 1024*1024)
    for path, content in edits.items():
        path.write_text(content)


def main():
    verb, *args = sys.argv[1:]
    paths = list(map(Path, args))
    if verb == "plan":
        dump(paths[0], plan())
    elif verb == "verify":
        verify(*paths)
    elif verb == "stage":
        stage(*paths)
    elif verb == "recheck":
        require(plan() == json.loads(paths[0].read_text()), "Release/gallery proof changed before push")
    else:
        raise ValueError("Invalid command")


if __name__ == "__main__":
    main()
