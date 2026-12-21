"""Publish the full repository Graphify data for the exact handbook revision."""
from __future__ import annotations

import argparse
import gzip
import hashlib
import importlib.util
from html import escape
import json
from pathlib import Path
import re
import shutil
import subprocess
from urllib.error import URLError
from urllib.parse import quote
from urllib.request import urlopen

# Load the generator by path: scripts/widgets/project.py also imports as "project".
_graph_spec = importlib.util.spec_from_file_location(
    "journal_docs_project_graph", Path(__file__).with_name("project") / "graph.py"
)
if _graph_spec is None or _graph_spec.loader is None:
    raise ImportError("Journal Graphify generator could not be loaded")
project_graph = importlib.util.module_from_spec(_graph_spec)
_graph_spec.loader.exec_module(project_graph)

PINNED_GRAPHIFY = "graphifyy 0.9.122"
LIVE_GRAPH_META = "https://eugggeneee.github.io/journal/docs/assets/graphify/snapshot-meta.json"


def digest(data: bytes):
    return hashlib.sha256(data).hexdigest()


def read_snapshot(root: Path):
    base = root / "graphify"
    try:
        info = json.loads((base / "manifest.json").read_bytes())
        payload = (base / "graph.json.gz").read_bytes()
        files = info["files"]
        commit = info["commit"]
        if not (re.fullmatch(r"[a-f0-9]{40,64}", commit)
                and isinstance(files, dict) and files
                and all(isinstance(p, str) and not p.startswith(("/", "\\")) and ".." not in p.split("/")
                        and re.fullmatch(r"[a-f0-9]{40,64}", oid)
                        for p, oid in files.items())
                and digest(project_graph.encode(files)) == info["treeSHA256"]
                and digest(payload) == info["graphSHA256"]):
            raise ValueError("Invalid Graphify manifest")
        data = json.loads(gzip.decompress(payload))
        project_graph.validate(data, files)
        return info, data
    except (OSError, EOFError, ValueError, TypeError, KeyError, AssertionError):
        return None


def public_graph(data: dict) -> dict:
    # Publish only the already verified shape; never pass the generator's raw
    # extraction/cache, repository tree manifest or machine-local paths to Pages.
    return {"nodes": [{key: value for key, value in n.items() if key in
                        {"id", "label", "file_type", "source_file", "source_location"}}
                       for n in data["nodes"]],
             "links": [{key: e[key] for key in ("source", "target", "relation")} for e in data["links"]]}


def equivalent_live_snapshot(root: Path, revision: str, live: dict) -> bool:
    """Only skip a repeat deploy if both the source tree and public graph match."""
    if not isinstance(live, dict) or live.get("treeMatches") is not True:
        return False
    snapshot = read_snapshot(root)
    if not snapshot:
        return False
    info, graph = snapshot
    files = project_graph.inventory(revision)
    return (info["files"] == files and info.get("tool") == live.get("tool") == PINNED_GRAPHIFY
            and info["treeSHA256"] == live.get("treeSha256")
            and digest(project_graph.encode(public_graph(graph))) == live.get("jsonSha256"))


def publish_graphify(root: Path, output: Path, revision: str, *, strict: bool = False):
    """Reuse only an identical verified tree, or generate from the requested Git tree."""
    files = project_graph.inventory(revision)
    snapshot = read_snapshot(root)
    if snapshot and snapshot[0]["files"] == files and snapshot[0].get("tool") == PINNED_GRAPHIFY:
        info, data = snapshot
        equivalent = True
    elif shutil.which("graphify"):
        data = project_graph.generate(revision, files)
        info = {"commit": revision, "tool": PINNED_GRAPHIFY,
                "date": subprocess.check_output(
                    ["git", "show", "-s", "--format=%cI", revision], cwd=root, text=True
                ).strip()}
        equivalent = True
    elif strict:
        raise RuntimeError("Graphify snapshot is stale; install graphifyy==0.9.122 for this build")
    elif snapshot:
        info, data = snapshot
        equivalent = False
    else:
        raise RuntimeError("No verifiable Graphify snapshot; install graphifyy==0.9.122 to generate one")

    graph = public_graph(data)
    project_graph.validate(graph, files if equivalent else info["files"])
    meta = {"revision": revision, "graphRevision": info["commit"], "treeMatches": equivalent,
            "graphDate": info.get("date", ""), "tool": info.get("tool", PINNED_GRAPHIFY),
            "nodes": len(graph["nodes"]), "links": len(graph["links"])}
    folder = output / "assets" / "graphify"
    folder.mkdir(parents=True, exist_ok=True)
    public = project_graph.encode(graph)
    packed = gzip.compress(public, compresslevel=9, mtime=0)
    meta["treeSha256"] = digest(project_graph.encode(files if equivalent else info["files"]))
    meta["sha256"] = digest(packed)
    meta["jsonSha256"] = digest(public)
    (folder / "snapshot.json").write_bytes(public)
    (folder / "snapshot.json.gz").write_bytes(packed)
    (folder / "snapshot-meta.json").write_bytes(project_graph.encode(meta))
    return meta


def graphify_markup(root_url: str, repository: str, meta: dict) -> str:
    root = escape(root_url, quote=True)
    repo = escape(repository, quote=True)
    revision = escape(meta["graphRevision"], quote=True)
    json_hash = escape(meta["jsonSha256"], quote=True)
    status = (f"Проверен по дереву сайта <code>{escape(meta['revision'][:12])}</code>."
              if meta["treeMatches"] else
              f"Предпросмотр: сохранённый снимок не соответствует коммиту сайта <code>{escape(meta['revision'][:12])}</code>.")
    return f'''
<section class="graphify-explorer" id="graphify" aria-labelledby="graphify-title"
         data-graphify data-root="{root}assets/graphify/" data-repo="{repo}" data-revision="{revision}"
         data-nodes="{meta['nodes']}" data-links="{meta['links']}" data-json-hash="{json_hash}"
         data-worker="{root}assets/graphify-layout.js?v={escape(meta["revision"], quote=True)}">
  <h2 id="graphify-title">Полный граф Graphify</h2>
  <p>{meta['nodes']} узлов · {meta['links']} связей · {escape(meta['tool'])}.
    <a href="{repo}/tree/{quote(revision)}">Коммит снимка <code>{revision[:12]}</code></a>. {status}</p>
  <p>Выберите файл или сущность. Все связи выбранного узла перечислены под схемой; на самой схеме видно до 12 соседей.</p>
  <p><a href="{root}assets/graphify/snapshot.json.gz?v={json_hash}">Скачать полный граф (.json.gz)</a> ·
    <a href="{root}assets/graphify/snapshot-meta.json?v={json_hash}">Происхождение и хэш</a></p>
  <button type="button" class="graphify-start" data-graph-start hidden>Открыть обозреватель</button>
  <p class="graphify-status" data-graph-status role="status"></p>
  <div class="graphify-map" data-graph-map hidden>
    <h3 data-graph-map-heading tabindex="-1">Карта всего графа</h3>
    <p>Показаны все {meta['nodes']} узлов и {meta['links']} связей. Цвет различает области исходников.
      Для разбора направления и типа связи выберите узел на карте или в списке ниже.</p>
    <div class="graphify-map-tools" role="group" aria-label="Управление картой">
      <button type="button" data-graph-zoom-out aria-label="Уменьшить карту" disabled>−</button>
      <output data-graph-zoom-value aria-label="Масштаб карты">100%</output>
      <button type="button" data-graph-zoom-in aria-label="Увеличить карту" disabled>+</button>
      <button type="button" data-graph-fit disabled>Весь граф</button>
      <button type="button" data-graph-center aria-label="Показать выбранный узел в центре" disabled>К узлу</button>
      <button type="button" data-graph-gestures aria-pressed="false" aria-describedby="graphify-gestures-help" disabled>Жесты карты</button>
    </div>
    <p id="graphify-gestures-help">Проведите по карте, чтобы прокрутить страницу. Включите «Жесты карты», чтобы двигать её пальцем и менять масштаб щипком.</p>
    <div class="graphify-stage">
      <canvas width="960" height="760" data-graph-canvas tabindex="0"
              aria-label="Карта связей: стрелки перемещают, плюс и минус масштабируют, Home показывает весь граф, Enter приближает выбранный узел. Полный текстовый список ниже."></canvas>
      <div class="graphify-tooltip" data-graph-tooltip aria-hidden="true" hidden></div>
    </div>
    <p class="graphify-layout-status" data-graph-layout-status role="status"></p>
    <ul class="graphify-legend" data-graph-legend aria-label="Цвета областей"></ul>
  </div>
  <div data-graph-view hidden>
    <div class="graphify-controls">
      <label>Найти файл или сущность <input type="search" data-graph-search placeholder="Например, ScheduleRepo"></label>
      <label>Узлы <select data-graph-select size="7"></select></label>
      <div class="graphify-pagination">
        <button type="button" data-graph-prev aria-label="Предыдущая страница узлов">Назад</button>
        <span data-graph-page></span>
        <button type="button" data-graph-next aria-label="Следующая страница узлов">Дальше</button>
      </div>
    </div>
    <div class="graphify-neighborhood">
      <h3 data-graph-title tabindex="-1"></h3>
      <p data-graph-source></p>
      <svg viewBox="0 0 640 440" width="640" height="440" data-graph-svg aria-hidden="true" focusable="false"></svg>
      <h4>Связи узла</h4>
      <p data-graph-count></p>
      <ol data-graph-edges></ol>
    </div>
  </div>
</section>
<link rel="stylesheet" href="{root}assets/graphify-explorer.css?v={escape(meta["revision"], quote=True)}">
<script src="{root}assets/graphify-explorer.js?v={escape(meta["revision"], quote=True)}" defer></script>
'''


def check_live():
    parser = argparse.ArgumentParser(description="Сравнить новый снимок с опубликованным Graphify")
    parser.add_argument("--check-live", metavar="COMMIT", required=True)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    from time import time_ns
    try:
        # Use the known public metadata only; an unavailable or stale response
        # can never stop a new build.
        with urlopen(f"{LIVE_GRAPH_META}?run={time_ns()}", timeout=8) as response:
            meta = json.loads(response.read(16384))
        matching = equivalent_live_snapshot(root, args.check_live, meta)
    except (OSError, URLError, ValueError, TypeError, subprocess.SubprocessError):
        matching = False
    print("true" if matching else "false")


if __name__ == "__main__":
    check_live()
