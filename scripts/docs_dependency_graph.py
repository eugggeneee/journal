"""Render a docs-site graph of literal internal dependencies from a Git revision."""
from __future__ import annotations

from collections import Counter, defaultdict
from html import escape
from io import BytesIO
from pathlib import Path
import posixpath
import re
import subprocess
from urllib.parse import quote

DIRECTIVE = re.compile(r"^\s*(import|export|part)\s+(?P<body>['\"][^;]*);", re.M)
URI = re.compile(r"""(?P<quote>['"])(?P<path>[^'"\n]+)(?P=quote)""")
LAYERS = {
    "entry": ("Вход", "lib/"),
    "ui": ("Интерфейс", "lib/ui"),
    "logic": ("Правила", "lib/logic"),
    "data": ("Данные", "lib/data"),
    "core": ("Основа", "lib/core"),
    "other": ("Другие", "lib/…"),
}


def read_dart_tree(root: Path, revision: str) -> dict[str, str]:
    if not re.fullmatch(r"[a-f0-9]{40,64}", revision):
        raise ValueError("The documentation graph expects a full Git revision")
    paths = [p for p in subprocess.check_output(
        ["git", "ls-tree", "-r", "--name-only", "-z", revision, "--", "lib"], cwd=root
    ).decode().split("\0") if p.endswith(".dart")]
    batch = subprocess.check_output(["git", "cat-file", "--batch"], cwd=root,
                                    input="".join(f"{revision}:{p}\n" for p in paths).encode())
    reader = BytesIO(batch)
    result = {}
    for path in paths:
        hdr = reader.readline().rstrip(b"\n").split()
        if len(hdr) != 3 or hdr[1] != b"blob":
            raise ValueError(f"Expected a tracked Git blob in documentation graph: {path}")
        body = reader.read(int(hdr[2]))
        if reader.read(1) != b"\n":
            raise ValueError(f"Invalid Git blob length: {path}")
        result[path] = body.decode("utf-8")
    return result


def directives(text: str):
    """Skip comments and multiline literals, preserving offsets and line breaks."""
    tokens = re.compile(r"""//[^\n]*|/\*|'''|\x22\x22\x22|['"]""")
    start = 0
    pieces = []
    pos = 0
    while hit := tokens.search(text, pos):
        kind = hit[0]
        if kind in {"'", '"'}:
            # Regular quoted URI literals must remain in the text. Do not treat
            # their contents as comments or a directive on the next line.
            stop = re.search(r"[\\\n" + kind + "]", text[hit.end():])
            pos = hit.end() if stop is None else hit.end() + stop.end()
            while stop is not None and text[pos - 1] == "\\":
                pos += 1
                stop = re.search(r"[\\\n" + kind + "]", text[pos:])
                pos = pos if stop is None else pos + stop.end()
            continue
        if kind.startswith("//"):
            end = hit.end()
        elif kind == "/*":
            end = hit.end()
            depth = 1
            while depth and (marker := re.search(r"/\*|\*/", text[end:])):
                end += marker.end()
                depth += 1 if marker[0] == "/*" else -1
            if depth:
                end = len(text)
        else:
            close = text.find(kind, hit.end())
            end = len(text) if close < 0 else close + 3
        pieces.append(text[start:hit.start()])
        pieces.append(re.sub(r"[^\n]", " ", text[hit.start():end]))
        start = pos = end
    pieces.append(text[start:])
    filtered = "".join(pieces)
    for match in DIRECTIVE.finditer(filtered):
        for value in URI.finditer(match["body"]):
            yield match[1], value["path"]


def graph(files: dict[str, str]) -> dict[str, dict[str, set[str]]]:
    result = {src: {} for src in files}
    for src, text in files.items():
        for directive, uri in directives(text):
            if uri.startswith("package:journal/"):
                dst = posixpath.normpath("lib/" + uri.removeprefix("package:journal/"))
            elif ":" not in uri:
                dst = posixpath.normpath(posixpath.join(posixpath.dirname(src), uri))
            else:
                continue
            if dst in files:
                result[src].setdefault(dst, set()).add(directive)
    return result


def layer(path: str) -> str:
    pieces = path.split("/")
    return "entry" if len(pieces) == 2 else pieces[1] if pieces[1] in LAYERS else "other"


def diagram(layers: list[str], counts: Counter) -> str:
    """A two-column directed graph: every line means at least one real cross-layer edge."""
    if not layers:
        return ""
    points = {name: 55 + i * 58 for i, name in enumerate(layers)}
    height = 94 + (len(layers) - 1) * 58
    out = [f'<svg viewBox="0 0 640 {height}" width="640" height="{height}" aria-hidden="true" focusable="false" '
           'font-family="system-ui, sans-serif" style="display:block;width:100%;height:auto;color:var(--primary)">',
           '<text x="20" y="21" font-size="17" fill="var(--quiet)">Откуда</text>',
           '<text x="500" y="21" font-size="17" fill="var(--quiet)">Куда</text>']
    for (src, dst), n in sorted(counts.items()):
        y1, y2 = points[src], points[dst]
        out.append(f'<path d="M142 {y1} C282 {y1}, 358 {y2}, 494 {y2}" fill="none" stroke="currentColor" '
                   f'stroke-opacity=".58" stroke-width="{min(1.6 + n ** .5 * .35, 5):.2f}"/>')
    for key in layers:
        y = points[key]
        title, _ = LAYERS[key]
        for x in (20, 500):
            out.append(f'<rect x="{x}" y="{y - 19}" width="120" height="38" rx="19" fill="var(--primary-soft)"/>'
                       f'<text x="{x + 60}" y="{y + 6}" text-anchor="middle" fill="var(--on-soft)" '
                       f'font-size="17" font-weight="650">{title}</text>')
        if any(dst == key for _, dst in counts):
            out.append(f'<path d="M489 {y - 5}l8 5-8 5Z" fill="currentColor"/>')
    return "".join(out) + "</svg>"


def dependency_graph_markup(root: Path, revision: str, repository: str) -> str:
    deps = graph(read_dart_tree(root, revision))
    incoming = defaultdict(dict)
    counts = Counter()
    groups = defaultdict(list)
    for src, edges in deps.items():
        groups[layer(src)].append(src)
        for dst, kinds in edges.items():
            incoming[dst][src] = kinds
            if layer(src) != layer(dst):
                counts[layer(src), layer(dst)] += 1
    layers = [name for name in LAYERS if groups[name]]

    def link(path: str) -> str:
        url = f"{repository}/blob/{revision}/{quote(path, safe='/')}"
        return f'<a href="{escape(url, quote=True)}"><code>{escape(path)}</code></a>'

    def list_edges(edges: dict[str, set[str]]) -> str:
        return ("<ul>" + "".join(f'<li>{link(path)} <small>({escape(", ".join(sorted(kinds)))})</small></li>'
                                 for path, kinds in sorted(edges.items())) + "</ul>") if edges else "<p>Нет.</p>"

    out = [
        '<section class="dependency-graph" aria-labelledby="dependency-graph-title">',
        '<h2 id="dependency-graph-title">Граф зависимостей Dart</h2>',
        f'<p>Коммит <code>{escape(revision[:12])}</code>. Файлов: {len(deps)}. '
        f'Направленных связей: {sum(map(len, deps.values()))}.</p>',
        '<figure class="doc-figure diagram">' + diagram(layers, counts) +
        '<figcaption>Слева слой файлов с директивами, справа слой их целей. '
        'Толщина линии растёт с числом связей; точные числа приведены ниже.</figcaption></figure>',
        '<details class="graph-summary"><summary>Межслойные связи</summary>',
        '<table><caption>Количество уникальных пар файлов по направлениям</caption>'
        '<thead><tr><th scope="col">Откуда</th><th scope="col">Куда</th><th scope="col">Связей</th></tr></thead><tbody>',
    ]
    for (src, dst), count in sorted(counts.items()):
        out.append(f'<tr><td>{LAYERS[src][1]}</td><td>{LAYERS[dst][1]}</td><td>{count}</td></tr>')
    out.append("</tbody></table></details><h3>Входящие и исходящие связи по файлам</h3>")
    for group in layers:
        files = groups[group]
        label, location = LAYERS[group]
        out.append(f'<details class="graph-layer"><summary>{label}: <code>{location}</code> · {len(files)}</summary>')
        for src in files:
            goes = deps[src]
            comes = incoming[src]
            out.append(f'<details class="graph-file"><summary><code>{escape(src)}</code> '
                       f'<small>({len(goes)} исход., {len(comes)} вход.)</small></summary>'
                       f'<p>Исходник: {link(src)}</p><p><strong>Исходящие</strong></p>{list_edges(goes)}'
                       f'<p><strong>Входящие</strong></p>{list_edges(comes)}</details>')
        out.append("</details>")
    return "".join(out) + "</section>"
