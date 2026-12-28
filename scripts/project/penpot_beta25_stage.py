"""Prepare the beta.25 Penpot files and catalog from an independently checked receipt.

This is a local staging step, not publication. It deliberately refuses to replace
an existing version, to use incomplete evidence, or to change the historical atlas.
The workflow performs the separate exact-release recheck and Git LFS round trip.
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import tempfile

TAG = "v1.1.1-beta.25"
VERSION = TAG[1:]
NEW = f"Journal-{VERSION}"
REPO = "https://github.com/eugggeneee/journal"
FOLDER = Path("docs/designs/penpot")
BASE_PAGES = 57
NEW_PAGES = 19
TOTAL_PAGES = BASE_PAGES + NEW_PAGES
WIDGET_RUN = 52191178118
WIDGET_IDS = {"iPhone": 18014037054, "iPad": 18011454274, "pixel_6": 18008263187, "pixel_tablet": 18012350177}


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def regular(path: Path) -> Path:
    require(path.is_file() and not path.is_symlink(), f"Expected regular file: {path}")
    return path


def digest(path: Path) -> str:
    with regular(path).open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def load_json(path: Path) -> dict:
    result = json.loads(regular(path).read_bytes())
    require(isinstance(result, dict), f"Expected JSON object: {path}")
    return result


def sha40(value: object) -> bool:
    return isinstance(value, str) and re.fullmatch(r"[0-9a-f]{40}", value) is not None


def sha64(value: object) -> bool:
    return isinstance(value, str) and re.fullmatch(r"[0-9a-f]{64}", value) is not None


def prefixed_sha256(value: object) -> bool:
    return isinstance(value, str) and value.startswith("sha256:") and sha64(value.removeprefix("sha256:"))


def positive(value: object) -> bool:
    return type(value) is int and value > 0


def replace_once(text: str, old: str, new: str, path: Path) -> str:
    require(text.count(old) == 1, f"Expected exactly one catalog anchor: {path}")
    return text.replace(old, new, 1)


def proof(plan_file: Path, out: Path) -> tuple[dict, dict, dict[Path, str]]:
    """Rebind the verified receipt to the exact plan, archive and capture manifest."""
    data = load_json(plan_file)
    files = {suffix: out / (NEW + suffix) for suffix in (".penpot", "-captures.json", "-release.json")}
    receipt = load_json(files["-release.json"])
    captures = load_json(files["-captures.json"])
    publication = data.get("publication")
    release = data.get("release")
    run = data.get("widgetRun")
    require(all(isinstance(value, dict) for value in (publication, release, run)),
            "Release, gallery and widget proof objects required")
    source = publication.get("sourceRevision")
    require(receipt.get("gallery") == data and receipt.get("release") == publication,
            "Verification receipt mismatch")
    require(publication.get("tag") == TAG and publication.get("releaseURL") == f"{REPO}/releases/tag/{TAG}"
            and sha40(source) and release.get("tag") == TAG and release.get("source") == source
            and release.get("channel") == "beta" and sha40(release.get("recipe"))
            and sha64(release.get("key")) and sha40(data.get("galleryCommit"))
            and data.get("path") == f"app-screens/releases/{TAG}/{release['key']}",
            "Exact release and gallery identity required")
    assets = publication.get("assets")
    require(publication.get("schema") == "journal-published-release-v1"
            and positive(publication.get("releaseId")) and bool(publication.get("publishedAt"))
            and isinstance(assets, list) and len(assets) == 2
            and all(isinstance(asset, dict) and prefixed_sha256(asset.get("digest"))
                    and positive(asset.get("size")) for asset in assets)
            and {asset.get("name") for asset in assets} == {f"Journal-{TAG}-android.apk", f"Journal-{TAG}-ios.ipa"},
            "Exactly the two verified published installers required")
    require(run.get("id") == WIDGET_RUN and positive(run.get("runAttempt")) and run.get("headSha") == source,
            "Exact native widget run required")
    artifact_proof = data.get("widgetArtifacts")
    require(isinstance(artifact_proof, dict) and set(artifact_proof) == set(WIDGET_IDS),
            "All four native widget device proofs required")
    for device, artifact_id in WIDGET_IDS.items():
        entry = artifact_proof[device]
        prefix = "widget-v2-ios-render" if device in {"iPhone", "iPad"} else "widget-v2-android"
        require(isinstance(entry, dict) and entry.get("id") == artifact_id and entry.get("run") == WIDGET_RUN
                and entry.get("name") == f"{prefix}-{device}-{WIDGET_RUN}" and prefixed_sha256(entry.get("digest"))
                and positive(entry.get("size")) and positive(entry.get("jobId")),
                f"Wrong native widget artifact proof: {device}")
    require(captures.get("identity") == {"tag": TAG, "source": source, "recipe": release["recipe"],
                                         "releaseKey": release["key"]}, "Capture identity mismatch")
    require(positive(receipt.get("archiveBytes")) and sha64(receipt.get("archiveSha256"))
            and sha64(receipt.get("capturesSha256")), "Archive and capture digests required")
    require(positive(receipt.get("originalFrames")) and positive(receipt.get("widgetFrames"))
            and receipt.get("pages") == TOTAL_PAGES and captures.get("basePages") == BASE_PAGES
            and captures.get("newPages") == NEW_PAGES
            and captures.get("nativeImageCount") == receipt["originalFrames"]
            and captures.get("widgetImageCount") == receipt["widgetFrames"],
            "Verified page or image counts mismatch")
    require(isinstance(captures.get("images"), list)
            and len(captures["images"]) == receipt["originalFrames"] + receipt["widgetFrames"],
            "Incomplete verified image manifest")
    hashes = {path: digest(path) for path in files.values()}
    require(hashes[files[".penpot"]] == receipt["archiveSha256"]
            and regular(files[".penpot"]).stat().st_size == receipt["archiveBytes"]
            and captures.get("outputSHA256") == receipt["archiveSha256"]
            and captures.get("outputBytes") == receipt["archiveBytes"], "Output changed after verification")
    require(hashes[files["-captures.json"]] == receipt["capturesSha256"],
            "Capture manifest changed after verification")
    return data, receipt, hashes


def catalog_updates(root: Path, data: dict, receipt: dict) -> dict[Path, tuple[bytes, bytes]]:
    """Render exact edits in memory; fail before staging if catalog drifted."""
    source = data["publication"]["sourceRevision"]
    release_url = data["publication"]["releaseURL"]
    gallery_sha = data["galleryCommit"]
    run = data["widgetRun"]
    widget_url = f"{REPO}/actions/runs/{run['id']}"
    gallery_url = f"{REPO}/tree/{gallery_sha}/{data['path']}"
    new_app = receipt["originalFrames"]
    new_widgets = receipt["widgetFrames"]
    total = new_app + new_widgets
    layout = ("01 — индекс; 02–03 — iOS и Android, семь видов виджетов; 04–09 — шесть разделов приложения iOS; "
              "10–15 — те же разделы Android; 16–19 — альбомные профили телефонов и планшетов. "
              "20–76 — прежние 57 страниц как исторический архив. Изменены только индексы прежних страниц "
              "и название документа; старые имена страниц, идентификаторы, слои и медиа сохранены.")
    provenance = (f"Всего новых кадров: {total}. Оригиналы экранов приложения из iOS Simulator и Android Emulator: {new_app}. "
                  f"Кадры контрольной матрицы системных виджетов: {new_widgets} (SwiftUI ImageRenderer; RemoteViews, "
                  "применённые на Android Emulator, и отдельные снимки производственного Android Configure Activity). "
                  "Сценарии, размеры, конфигурации, темы, профили и происхождение указаны в реестре. "
                  "Это не фотографии физических устройств, не доказательство показа в каждом системном лаунчере "
                  "и не покадровая съёмка анимаций. Живой импорт и клики в Penpot не проверялись.")
    updates: dict[Path, tuple[bytes, bytes]] = {}

    def edit(relative: Path, old: str, new: str) -> None:
        file = regular(root / relative)
        if file in updates:
            before, text = updates[file]
        else:
            before = text = file.read_bytes()
        after = replace_once(text.decode("utf-8"), old, new, file).encode("utf-8")
        updates[file] = before, after

    title = f"## Текущий экспорт · {VERSION}"
    section = (f"{title}\n\n"
               f"[Скачать файл]({REPO}/raw/refs/heads/main/docs/designs/penpot/{NEW}.penpot) · "
               f"[Перечень фреймов и источников]({NEW}-captures.json) · [Спецификация проверенного выпуска]({NEW}-release.json) · "
               f"[Релиз]({release_url}) · [Исходники]({REPO}/commit/{source})\n\n"
               f"{layout}\n\n{provenance}\n\n"
               f"[Неизменяемый архив экранов]({gallery_url}) · [Нативные проверки виджетов]({widget_url}); "
               f"сборка матрицы — попытка {run['runAttempt']}.\n\n"
               f"SHA-256: `{receipt['archiveSha256']}`. Размер: {receipt['archiveBytes']} байт. "
               "Откройте скачанный `.penpot` через **Import files** без распаковки.\n\n")
    edit(FOLDER / "README.md", "## Текущий экспорт · 1.1.1-beta.22",
         section + "## Исторический экспорт · 1.1.1-beta.22")
    designs = Path("docs/designs/README.md")
    edit(designs,
         "Актуальный атлас: [Journal 1.1.1-beta.22](penpot/Journal-1.1.1-beta.22.penpot) · [кадры и источники](penpot/Journal-1.1.1-beta.22-captures.json).",
         f"Актуальный атлас: [Journal {VERSION}](penpot/{NEW}.penpot) · [кадры и источники](penpot/{NEW}-captures.json) · "
         f"[проверка](penpot/{NEW}-release.json).")
    edit(designs, "[Предыдущий атлас Journal 1.1.1-beta.20]",
         "[Предыдущий атлас Journal 1.1.1-beta.22](penpot/Journal-1.1.1-beta.22.penpot) · "
         "[Архив Journal 1.1.1-beta.20]")
    edit(FOLDER / "STATES.md", "# Состояния Journal · 1.1.1-beta.22",
         f"# Состояния Journal · {VERSION}\n\n"
         "## 01–19 · Текущие кадры beta.25\n\n"
         f"[Реестр всех новых кадров и точных источников]({NEW}-captures.json) · "
         f"[Проверка выпуска]({NEW}-release.json). {layout}\n\n"
         f"{provenance}\n\n"
         "Ниже — исторический каталог с номерами из исходных версий; эти номера не равны позиции страниц в новом атласе.")
    # The old lead paragraph and workflow documentation remain historically useful,
    # but must no longer describe the current atlas as beta.22.
    handbook = Path("docs/handbook/design/penpot.md")
    edit(handbook, "В **1.1.1-beta.22**",
         f"В актуальном **{VERSION}**: {layout} [Кадры и происхождение](../../designs/penpot/{NEW}-captures.json). "
         f"{provenance}\n\nВ исторической версии **1.1.1-beta.22**")
    edit(handbook, "### Обновление атласа после beta.23",
         "### Обновление атласа после beta.25\n\n"
         "Сначала запустите штатный пак экранов для опубликованного тега и SHA (канал `beta`, без режима smoke). "
         "[Workflow атласа beta.25](../../../.github/workflows/penpot-beta25.yml) связывает полный архив из шести "
         "профилей с успешным прогоном Release и четырьмя проверками виджетов одного исходного коммита. "
         "Проверяемый файл сохраняется в артефактах; при `publish_branch=true` workflow готовит отдельную ветку с Git LFS, "
         "проверяет повторную загрузку и не изменяет опубликованный тег. Текущий каталог обновляется лишь после слияния проверенной ветки.\n\n"
         "### Исторический маршрут после beta.23")
    delivery = Path("docs/handbook/engineering/delivery.md")
    delivery_path = regular(root / delivery)
    before = delivery_path.read_bytes()
    require(f"### Проверенный выпуск {TAG}".encode() not in before,
            "Current release documentation already exists")
    section_delivery = (f"\n\n### Проверенный выпуск {TAG} и синхронизация дизайна\n\n"
                        f"[Опубликованные APK и IPA]({release_url}) · [Release и нативные проверки]({widget_url}) · "
                        f"[Спецификация проверенного выпуска](../../designs/penpot/{NEW}-release.json). "
                        f"Точный исходный коммит `{source}`. В нативной матрице четыре профиля, "
                        f"успешная попытка прогона {run['runAttempt']}. Публичный тег не изменялся при съёмке и сборке атласа. "
                        "Идентичность опубликованных установщиков, их размеры и SHA-256 сохранены в спецификации; "
                        "наличие установщика не является отдельным подтверждением его установки на физическое устройство.\n\n"
                        f"[Неизменяемый архив экранов]({gallery_url}) · [Workflow атласа beta.25]"
                        "(../../../.github/workflows/penpot-beta25.yml). "
                        f"Оригиналы экранов: {new_app}; кадры матрицы виджетов: {new_widgets}. Все сняты из одной версии; "
                        "предыдущие 57 страниц сохранены. Workflow проверяет полный архив, исходные изображения, идентичность "
                        "релиза и привязки слоёв, а при подготовке ветки публикует LFS-объект и проверяет его повторную загрузку. "
                        "Penpot не является дополнительным вложением GitHub Release.\n")
    updates[delivery_path] = before, before.rstrip(b"\n") + section_delivery.encode("utf-8")
    return updates


def stage(plan_file: Path, out: Path, *, root: Path | None = None) -> None:
    """Stage all files without replacing any previous version or partial catalog."""
    root = Path.cwd() if root is None else Path(root)
    data, receipt, hashes = proof(Path(plan_file), Path(out))
    folder = root / FOLDER
    require(folder.is_dir() and not folder.is_symlink(), "Expected atlas catalog directory")
    targets = {src: folder / src.name for src in hashes}
    for dest in targets.values():
        require(not dest.exists() and not dest.is_symlink(), f"Never overwrite an existing version: {dest}")
    updates = catalog_updates(root, data, receipt)
    # Prepare and independently hash copies on the destination filesystem. Only
    # then create final files exclusively via hard links and switch the catalog.
    # A missing/doubled anchor or failed copy never exposes a partially new atlas.
    with tempfile.TemporaryDirectory(prefix=".beta25-stage-", dir=folder) as temp:
        tempdir = Path(temp)
        for src in targets:
            copy = tempdir / src.name
            shutil.copyfile(src, copy)
            require(digest(copy) == hashes[src] and digest(src) == hashes[src],
                    f"Output changed while staging: {src.name}")
        installed: list[Path] = []
        changed: list[Path] = []
        docs = []
        for idx, (path, (before, after)) in enumerate(updates.items()):
            candidate = tempdir / f"doc-{idx}.md"
            backup = tempdir / f"backup-{idx}.md"
            candidate.write_bytes(after)
            backup.write_bytes(before)
            mode = path.stat().st_mode & 0o777
            candidate.chmod(mode)
            backup.chmod(mode)
            docs.append((path, candidate, backup, before))
        try:
            for src, dest in targets.items():
                os.link(tempdir / src.name, dest)  # Atomic no-overwrite.
                installed.append(dest)
            for path, candidate, _, before in docs:
                require(regular(path).read_bytes() == before, f"Catalog changed while staging: {path}")
                os.replace(candidate, path)
                changed.append(path)
        except BaseException:
            for path, _, backup, _ in docs:
                if path in changed:
                    os.replace(backup, path)
            for dest in installed:
                dest.unlink()
            raise
