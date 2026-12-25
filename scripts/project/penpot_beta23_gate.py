"""Plan, independently verify, and stage the beta.23 Penpot review branch."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "screenshots"))
from app_release import identify, recipe_digest, release_key, api
from app_capture import DIRS

TAG = "v1.1.1-beta.23"
BASE = Path("docs/designs/penpot/Journal-1.1.1-beta.22.penpot")
BASE_SHA = "3fc10d4d19bdc01651044dd630d438d23636a8dbcaa98f1bd28627814041e48a"
BASE_SIZE = 557579949
NEW = "Journal-1.1.1-beta.23"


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


def release_receipt(source):
    meta = identify("beta", TAG, source)
    release = api(f"releases/tags/{TAG}")
    assets = sorted((dict(name=a["name"], digest=a["digest"], size=a["size"])
                     for a in release["assets"]), key=lambda x: x["name"])
    require({a["name"]: a["digest"] for a in assets} == meta["assets"] and
            len(assets) == 2 and all(a["size"] > 0 for a in assets),
            "Release assets must be exactly the APK and IPA")
    return {
        "schema": "journal-published-release-v1", "tag": TAG,
        "sourceRevision": source, "releaseId": meta["release_id"],
        "publishedAt": release["published_at"], "assets": assets,
        "releaseURL": release["html_url"],
    }


def plan():
    source, gallery, key = [os.environ[k] for k in ("SOURCE_SHA", "GALLERY_SHA", "GALLERY_KEY")]
    require(re.fullmatch(r"[a-f0-9]{40}", source) and re.fullmatch(r"[a-f0-9]{40}", gallery)
            and re.fullmatch(r"[a-f0-9]{64}", key), "Invalid exact revision or gallery key")
    meta = identify("beta", TAG, source)
    archive_path = f"app-screens/releases/{TAG}/{key}"
    index = raw(gallery, f"app-screens/index/{key}.json")
    active = raw(gallery, "app-screens/channels/beta.json")
    record = index["release"]
    require(record["tag"] == TAG and record["source"] == source and record["key"] == key
            and record["channel"] == "beta" and index["published"] == meta,
            "Archive is not from the exact published beta.23")
    require(active["path"] == archive_path and active["tree"] == index["tree"]
            and active["published"] == meta and active["release"] == record,
            "Gallery is not the active verified beta archive at the pinned commit")
    require(git("rev-parse", f"{gallery}:{archive_path}") == index["tree"] and
            git("rev-parse", f"{gallery}:pack/beta") == active["galleryTree"],
            "Archive or gallery tree mismatch")
    recipe = record["recipe"]
    require(recipe_digest(Path.cwd(), recipe) == record["digest"] and
            release_key(meta, record["digest"], record["runner"]) == key,
            "Gallery recipe digest mismatch")
    require(git("show", f"{source}:scripts/screenshots/landscape-layout.txt") == "landscape-v1",
            "Complete wide native gallery required")
    # We preserve the earlier two native widget pages as historical evidence only.
    # No unchanged-native claim unless actual widget code closure stayed identical.
    prior = "990d282de5a16786de9e20b4276f3d43665156b7"
    widget_paths = ["scripts/widgets", "lib/data/widget_store_v2.dart", "lib/logic/widget_catalog_v2.dart",
                    "lib/logic/widget_refresh.dart", "lib/ui/app/widget_sync.dart", "ios", "android"]
    changed = git("diff", "--name-only", prior, source, "--", *widget_paths).splitlines()
    require(not changed, "Native widget code changed; obtain fresh native widget proof instead of carrying beta.22")
    return {**index, "path": archive_path, "galleryCommit": gallery,
            "publication": release_receipt(source), "widgetSourceRevision": prior}


def verify(plan_file, out, originals):
    data = json.loads(plan_file.read_text())
    target = out / (NEW + ".penpot")
    manifest = json.loads((out / (NEW + "-captures.json")).read_text())
    require(hash_file(BASE) == BASE_SHA and BASE.stat().st_size == BASE_SIZE,
            "Base archive digest mismatch")
    # Independently retain every historical entry exactly, except title and deterministic page index shift.
    with zipfile.ZipFile(BASE) as old, zipfile.ZipFile(target) as new:
        require(new.testzip() is None, "Corrupt archive")
        require(len(new.namelist()) == len(set(new.namelist())), "Duplicate new entries")
        require(set(old.namelist()) <= set(new.namelist()), "Historical entry removed")
        old_manifest = json.loads(old.read("manifest.json"))
        new_manifest = json.loads(new.read("manifest.json"))
        file_id = old_manifest["files"][0]["id"]
        metadata = f"files/{file_id}.json"
        new_manifest["files"][0]["name"] = old_manifest["files"][0]["name"]
        require(new_manifest == old_manifest, "Historical manifest structure changed")
        old_meta, new_meta = json.loads(old.read(metadata)), json.loads(new.read(metadata))
        new_meta["name"] = old_meta["name"]
        require(new_meta == old_meta, "Historical file metadata changed")
        page_prefix = f"files/{file_id}/pages/"
        for entry in old.namelist():
            if entry in ("manifest.json", metadata):
                continue
            if entry.startswith(page_prefix) and entry.count("/") == 3 and entry.endswith(".json"):
                old_page = json.loads(old.read(entry))
                new_page = json.loads(new.read(entry))
                old_page["index"] += 17
                require(old_page == new_page, f"Historical page changed beyond index shift: {entry}")
                continue
            with old.open(entry) as before, new.open(entry) as after:
                require(hashlib.file_digest(before,"sha256").digest() ==
                        hashlib.file_digest(after,"sha256").digest(), f"Historical entry changed: {entry}")
        profile_images = sorted(originals.rglob("*.png"))
        require(profile_images, "No verified screenshots")
        expected = {(profile, path.relative_to(originals / prefix).as_posix()): hash_file(path)
                    for profile, prefix in DIRS.items()
                    for path in (originals / prefix).rglob("*.png")}
        require(len(expected) == len(profile_images), "Unexpected original profile")
        known = set(expected.values())
        archive_images = set()
        for entry in new.namelist():
            if entry.startswith("objects/") and entry.endswith(".png"):
                with new.open(entry) as image:
                    archive_images.add(hashlib.file_digest(image, "sha256").hexdigest())
        require(known <= archive_images, "Missing original screenshot bytes")
        pages = [json.loads(new.read(n)) for n in new.namelist()
                 if n.startswith(page_prefix) and n.count("/") == 3]
        require(len(pages) == 74 and sorted(p["index"] for p in pages) == list(range(74)),
                "Expected 57 historical, one index and 16 current app pages")
    # Generator owns exact per-frame media/shape links; reject capture manifest missing any originals.
    actual = {(row["profile"], row["path"]): row["sha256"] for row in manifest.get("images", [])}
    require(actual == expected and len(manifest["images"]) == len(actual),
            "Capture manifest missing or duplicating original image digest/path")
    require(manifest["identity"] == {
        "tag": TAG, "source": data["publication"]["sourceRevision"],
        "recipe": data["release"]["recipe"], "releaseKey": data["release"]["key"]},
        "Capture manifest release identity mismatch")
    require(manifest["nativeImageCount"] == len(expected) and manifest["newPages"] == 17
            and manifest["basePages"] == 57 and manifest["outputSHA256"] == hash_file(target)
            and manifest["outputBytes"] == target.stat().st_size,
            "Capture manifest counts or archive digest mismatch")
    summary = {"archiveSha256": hash_file(target), "archiveBytes": target.stat().st_size,
               "originalFrames": len(profile_images), "uniqueOriginalPng": len(known),
               "pages": len(pages), "release": data["publication"], "gallery": data}
    dump(out / (NEW + "-release.json"), summary)
    print(json.dumps(summary, ensure_ascii=False, indent=2))


def replace(path, before, after):
    text = path.read_text()
    require(before in text, f"Expected documented section missing: {path}")
    path.write_text(text.replace(before, after, 1))


def stage(plan_file, out):
    data = json.loads(plan_file.read_text())
    receipt = json.loads((out / (NEW + "-release.json")).read_text())
    require(receipt["gallery"] == data, "Verification receipt mismatch")
    require(hash_file(out / (NEW + ".penpot")) == receipt["archiveSha256"], "Output changed after verification")
    folder = BASE.parent
    for suffix in (".penpot", "-captures.json", "-release.json"):
        src = out / (NEW + suffix)
        dest = folder / src.name
        require(not dest.exists(), "Never overwrite an existing version")
        shutil.copyfile(src, dest)
    title = f"## Текущий экспорт · 1.1.1-beta.23"
    source = data["publication"]["sourceRevision"]
    section = (f"{title}\n\n"
               f"[Скачать атлас]({NEW}.penpot) · [Кадры и источники]({NEW}-captures.json) · "
               f"[Публикация и проверка]({NEW}-release.json) · [Исходники](https://github.com/{os.environ['GITHUB_REPOSITORY']}/commit/{source})\n\n"
               f"Страницы 01–17 (01 — индекс): {receipt['originalFrames']} оригинальных кадров приложения на iOS Simulator и Android Emulator, "
               "светлая/тёмная темы, портретные и альбомные профили телефона и планшета. "
               "Прежние 57 страниц перенесены в 18–74; изменены только индексы страниц, все имена, идентификаторы, слои и медиа сохранены. Страницы 18–19 — доказательства виджетов beta.22, "
               "не новая съёмка beta.23. Живой импорт в Penpot и физические устройства не проверены.\n\n"
               f"SHA-256: `{receipt['archiveSha256']}`. Размер: {receipt['archiveBytes']} байт.\n\n")
    replace(folder / "README.md", "## Текущий экспорт · 1.1.1-beta.22", section + "## Исторический экспорт · 1.1.1-beta.22")
    replace(Path("docs/designs/README.md"),
            "Актуальный атлас: [Journal 1.1.1-beta.22](penpot/Journal-1.1.1-beta.22.penpot) · [кадры и источники](penpot/Journal-1.1.1-beta.22-captures.json).",
            f"Актуальный атлас: [Journal 1.1.1-beta.23](penpot/{NEW}.penpot) · [кадры и источники](penpot/{NEW}-captures.json).")
    replace(folder / "STATES.md", "# Состояния Journal · 1.1.1-beta.22",
            f"# Состояния Journal · 1.1.1-beta.23\n\n[Все новые кадры]({NEW}-captures.json) на страницах 01–17; страницы 18–19 — нативные доказательства beta.22. Исторический каталог ниже.")
    replace(Path("docs/handbook/design/penpot.md"), "В **1.1.1-beta.22**",
            f"В **1.1.1-beta.23** страницы 01–17 показывают текущие оригиналы приложения; [реестр]({ '../../designs/penpot/' + NEW + '-captures.json'}) указывает профиль и SHA. Виджеты сохранены с beta.22.\n\nВ **1.1.1-beta.22**")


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
