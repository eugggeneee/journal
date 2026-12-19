"""Combine the current Journal design and its protected historical pages offline."""
import argparse
import hashlib
import json
from pathlib import Path
import zipfile

DESIGN = Path(__file__).resolve().parents[2] / "docs/designs/penpot"
CURRENT = DESIGN / "Journal-1.1.1-beta.12.penpot"
HISTORY = DESIGN / "Journal-beta.14-atlas.penpot"
CURRENT_SHA = "668ca12acee32e1a050e86b66820b7b15e7041f88bc68f75f2089ec9b27d9795"
HISTORY_SHA = "29a6b2a4401f3916851a576dc77c1d155035d64ee35e04c88799e4b31ffd0da3"


def verify(path, expected):
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    if digest.hexdigest() != expected:
        raise ValueError(f"Контрольная сумма не совпала для {path.name}")


def encode(data):
    return json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode()


def assemble(output):
    verify(CURRENT, CURRENT_SHA)
    verify(HISTORY, HISTORY_SHA)
    # Retain the old document ID so all local references in the original layers
    # keep working. New layers only reference page, shape and media IDs.
    with zipfile.ZipFile(CURRENT) as current, zipfile.ZipFile(HISTORY) as history:
        new = json.loads(current.read("manifest.json"))["files"][0]
        manifest = json.loads(history.read("manifest.json"))
        old = manifest["files"][0]
        if new["features"] != old["features"]:
            raise ValueError("Разные версии формата Penpot")
        name = new["name"] + " · с архивом"
        old["name"] = name
        source = "files/" + new["id"] + "/"
        dest = "files/" + old["id"] + "/"
        metadata = dest[:-1] + ".json"
        page_count = sum(n.startswith(source + "pages/") and n.count("/") == 3
                         for n in current.namelist())
        with zipfile.ZipFile(output, "x") as result:
            def add(path, data):
                if path in result.NameToInfo:
                    raise ValueError(f"Повторный объект {path}")
                info = zipfile.ZipInfo(path, (2026, 12, 18, 14, 42, 0))
                result.writestr(info, data, zipfile.ZIP_DEFLATED, compresslevel=7)

            add("manifest.json", encode(manifest))
            add(metadata, encode(dict(json.loads(history.read(metadata)), name=name)))
            for path in current.namelist():
                if path.startswith(source) or path.startswith("objects/"):
                    add(path.replace(source, dest, 1), current.read(path))
            for path in history.namelist():
                if path in {"manifest.json", metadata, dest + "tokens.json"}:
                    continue
                data = history.read(path)
                if path.startswith(dest + "pages/") and path.count("/") == 3:
                    page = json.loads(data)
                    page["index"] += page_count
                    page["name"] = "Архив  /  " + page["name"]
                    data = encode(page)
                add(path, data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="Новый файл .penpot")
    assemble(parser.parse_args().output)
