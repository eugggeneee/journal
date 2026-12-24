#!/usr/bin/env python3
"""Build Journal's GitHub Pages handbook from tracked Markdown and code refs."""
from __future__ import annotations

import os
import argparse
from dataclasses import dataclass
from html import escape
from html.parser import HTMLParser
import hashlib
import json
from pathlib import Path, PurePosixPath
import posixpath
import re
import shutil
from string import Template
import subprocess
import tempfile
from urllib.parse import quote, unquote, urlsplit, urlunsplit
from xml.etree import ElementTree

from markdown_it import MarkdownIt

from docs_capture_frames import publish_capture_housings
from docs_dependency_graph import dependency_graph_markup
from docs_graphify import graphify_markup, publish_graphify
from docs_repository_map import repository_map_markup

ROOT = Path(__file__).resolve().parents[1]
HANDBOOK = ROOT / "docs/handbook"
SITE = ROOT / "docs/site"
REPO = "https://github.com/eugggeneee/journal"
GROUPS = {
    "user": ("Пользователям", "Установка, расписание, личные записи и решение проблем.", "book"),
    "engineering": ("Разработчикам", "Устройство приложения, данные, тестирование и выпуск.", "code"),
    "design": ("Дизайн", "Цвета, формы, движение, доступность и макеты Penpot.", "shape"),
    "reference": ("Справочник", "Версии, платформы, карта исходников и правила обновления.", "list"),
}
ORDER = {
    "start": 10, "home-schedule": 20, "records": 30, "settings-data": 40,
    "notifications-widgets": 50, "troubleshooting": 60, "architecture": 10,
    "data-and-privacy": 20, "schedule-and-notifications": 30, "native-widgets": 40,
    "delivery": 50, "foundations": 10, "accessibility-motion": 20, "penpot": 30,
    "generated": 10, "screen-atlas": 20, "repository-map": 30, "maintenance": 50,
}
ICON = {
    "home": "M3 10.5 12 4l9 6.5M5 10v10h5v-6h4v6h5V10",
    "chevron": "m6 9 6 6 6-6",
    "menu": "M4 6h16M4 12h16M4 18h16",
    "search": "M20 20l-4-4M18 11a7 7 0 1 1-14 0 7 7 0 0 1 14 0Z",
    "theme": "M12 3a9 9 0 1 0 9 9 7 7 0 0 1-9-9Z",
    "book": "M5 4h13v16H6a2 2 0 0 1 0-4h12M5 4v13m3-8h7",
    "code": "m7 7-5 5 5 5m10-10 5 5-5 5m-3-14-4 18",
    "shape": "M12 4c3 0 6 3 6 6 0 4 3 4 3 7 0 2-2 3-4 3H7c-3 0-4-2-4-4 0-3 4-4 4-7 0-3 2-5 5-5Z",
    "list": "M4 5h16M4 12h16M4 19h16m-16-3v6",
    "arrow": "M4 12h15m-6-6 6 6-6 6",
}
MD = MarkdownIt("commonmark", {"html": False, "typographer": False}).enable("table")


def icon(name: str) -> str:
    return (
        '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" '
        'stroke="currentColor" stroke-width="1.8" stroke-linecap="round" '
        f'stroke-linejoin="round" aria-hidden="true"><path d="{ICON[name]}"/></svg>'
    )


def heading_id(text: str) -> str:
    return re.sub(r"[^\w-]", "", re.sub(r"\s+", "-", text.strip().lower()), flags=re.UNICODE) or "section"


def inline_plain(token) -> str:
    if token.children:
        return "".join(part.content if part.type in {"text", "code_inline", "image"} else
                       " " if part.type in {"softbreak", "hardbreak"} else "" for part in token.children)
    return token.content


@dataclass
class Page:
    file: Path
    route: PurePosixPath
    group: str
    title: str
    summary: str
    tokens: list
    headings: list[tuple[int, str, str]]
    excerpts: list[dict[str, str]]

    @property
    def output(self) -> PurePosixPath:
        return self.route / "index.html"

    @property
    def url(self) -> str:
        value = self.route.as_posix()
        return "./" if value == "." else f"{value}/"


def read_page(path: Path, group: str) -> Page:
    text = path.read_text(encoding="utf-8")
    tokens = MD.parse(text)
    title = ""
    summary = ""
    headings = []
    used = {"content"}
    excerpts = [{"heading": "", "anchor": "", "body": ""}]
    for idx, token in enumerate(tokens):
        if token.type == "heading_open":
            level = int(token.tag[1:])
            name = inline_plain(tokens[idx + 1])
            slug = heading_id(name)
            identifier = slug
            serial = 1
            while identifier in used:
                serial += 1
                identifier = f"{slug}-{serial}"
            used.add(identifier)
            token.attrSet("id", identifier)
            if level == 1:
                if title:
                    raise ValueError(f"{path}: more than one H1")
                title = name
            else:
                headings.append((level, name, identifier))
                excerpts.append({"heading": name, "anchor": identifier, "body": ""})
        elif token.type == "inline" and tokens[idx - 1].type != "heading_open":
            plain = inline_plain(token)
            excerpts[-1]["body"] += " " + plain
            if not summary and tokens[idx - 1].type == "paragraph_open":
                summary = " ".join(plain.split())[:220]
    if not title:
        raise ValueError(f"{path}: missing H1")
    route = PurePosixPath() if group == "" else PurePosixPath(group, path.stem)
    return Page(path, route, group, title, summary, tokens, headings, excerpts)


def relative(current: Page, target: Page) -> str:
    return posixpath.relpath(target.route, current.route) + "/"


def source_url(path: Path, revision: str) -> str:
    rel = path.relative_to(ROOT).as_posix()
    return f"{REPO}/{'tree' if path.is_dir() else 'blob'}/{revision}/{quote(rel, safe='/')}"


def rewrite(page: Page, pages: dict[Path, Page], revision: str, dimensions: dict[str, tuple[int, int]] | None = None) -> None:
    for token in page.tokens:
        for child in token.children or []:
            field = {"link_open": "href", "image": "src"}.get(child.type)
            if not field:
                continue
            original = child.attrGet(field)
            if not original:
                continue
            url = urlsplit(original)
            if url.scheme or url.netloc:
                if url.scheme.lower() not in ("https", "http", "mailto"):
                    raise ValueError(f"{page.file}: disallowed link {original}")
                if child.type == "image":
                    raise ValueError(f"{page.file}: external images are not published: {original}")
                continue
            fragment = unquote(url.fragment)
            dest = (page.file.parent / unquote(url.path)).resolve() if url.path else page.file
            if not dest.is_relative_to(ROOT) or not dest.exists():
                raise ValueError(f"{page.file.relative_to(ROOT)}: missing repository target {original}")
            target = pages.get(dest)
            if target:
                if fragment and fragment not in {i for _, _, i in target.headings} | {"content", heading_id(target.title)}:
                    raise ValueError(f"{page.file.relative_to(ROOT)}: unknown anchor {original}")
                path = relative(page, target) if url.path else ""
            else:
                figures = SITE / "assets/figures"
                if child.type == "image":
                    if not dest.is_file() or not dest.is_relative_to(figures) or dest.suffix not in {".svg", ".webp", ".png"}:
                        raise ValueError(f"{page.file}: image must be a local handbook figure: {original}")
                    path = relative(page, pages[HANDBOOK / "README.md"]) + "assets/figures/" + quote(dest.relative_to(figures).as_posix(), safe="/")
                    if dimensions is not None:
                        if dest.name not in dimensions:
                            raise ValueError(f"{page.file}: image dimensions missing for {dest.name}")
                        width, height = dimensions[dest.name]
                        child.attrSet("width", str(width))
                        child.attrSet("height", str(height))
                else:
                    path = source_url(dest, revision)
            child.attrSet(field, urlunsplit(("", "", path, url.query, quote(fragment) if fragment else "")))


def mockup_preview(source: str, housing: dict | None) -> str:
    if not housing:
        return source
    base, separator, _ = source.rpartition("assets/figures/")
    if not separator:
        raise ValueError(f"Unknown location for framed capture: {source}")
    return base + "assets/mockups/" + quote(housing["file"])


def article_html(page: Page, housings: dict[str, dict] | None = None) -> str:
    """Turn standalone Markdown illustrations into semantic grouped figures."""
    result = []
    idx = 0
    open_grid = False
    start = 0
    while idx < len(page.tokens):
        window = page.tokens[idx:idx + 3]
        img = None
        if len(window) == 3:
            a, b, c = window
            if (a.type == "paragraph_open" and a.level == 0 and b.type == "inline"
                    and c.type == "paragraph_close" and b.children and len(b.children) == 1
                    and b.children[0].type == "image"):
                img = b.children[0]
        if img:
            if not open_grid:
                result.append(MD.renderer.render(page.tokens[start:idx], MD.options, {}))
                result.append('<div class="visual-grid">')
                open_grid = True
            source = img.attrGet("src")
            url = escape(source, quote=True)
            desc = escape(inline_plain(img), quote=True)
            caption = escape(img.attrGet("title") or inline_plain(img))
            name = PurePosixPath(unquote(urlsplit(source).path)).name
            diagram = " diagram" if name.endswith(".svg") else " capture"
            housing = (housings or {}).get(name)
            image = escape(mockup_preview(source, housing), quote=True)
            frame = f' data-device-housing="{escape(housing["model"], quote=True)}"' if housing else ""
            width, height = (housing["width"], housing["height"]) if housing else (img.attrGet("width"), img.attrGet("height"))
            size = f' width="{width}" height="{height}"' if width and height else ""
            result.append(f'<figure class="doc-figure{diagram}"{frame}><a href="{url}"><img src="{image}" alt="{desc}"{size} loading="lazy" decoding="async"></a><figcaption>{caption}</figcaption></figure>')
            idx += 3
            start = idx
            continue
        if open_grid:
            result.append("</div>")
            open_grid = False
        idx += 1
    if open_grid:
        result.append("</div>")
    result.append(MD.renderer.render(page.tokens[start:], MD.options, {}))
    return "".join(result)


def page_link(current: Page, item: Page) -> str:
    selected = ' aria-current="page"' if current == item else ""
    return f'<a href="{escape(relative(current, item))}"{selected}>{escape(item.title)}</a>'


def nav(page: Page, home: Page, catalog: dict[str, list[Page]]) -> str:
    current = ' aria-current="page"' if page == home else ""
    pieces = [
        f'<div class="rail-home"><a href="{escape(relative(page, home))}"{current}>'
        f'{icon("home")}<span>Главная</span></a></div>'
    ]
    open_group = "user" if page == home else page.group
    for group, (title, _, graphic) in GROUPS.items():
        if not catalog[group]:
            continue
        expanded = " open" if group == open_group else ""
        pieces.append(
            f'<details class="rail-group" data-section="{escape(group)}"{expanded}><summary>'
            f'<span class="rail-group-icon">{icon(graphic)}</span><span>{escape(title)}</span>'
            f'<span class="rail-group-chevron">{icon("chevron")}</span></summary><ul class="rail-links">'
        )
        for item in catalog[group]:
            selected = ' aria-current="page"' if page == item else ""
            pieces.append(
                f'<li><a href="{escape(relative(page, item))}"{selected}><span>{escape(item.title)}</span></a></li>'
            )
        pieces.append("</ul></details>")
    return "".join(pieces)

def toc(page: Page) -> str:
    if not page.headings:
        return ""
    items = "".join(
        f'<li class="toc-level-{level}"><a href="#{quote(anchor)}">{escape(name)}</a></li>'
        for level, name, anchor in page.headings if level <= 3
    )
    return f'<aside class="toc"><nav aria-label="На этой странице"><h2>На этой странице</h2><ul>{items}</ul></nav></aside>'


def homepage(page: Page, catalog: dict[str, list[Page]]) -> str:
    groups = []
    for group, (title, intro, graphic) in GROUPS.items():
        if not catalog[group]:
            continue
        links = "".join(f"<li>{page_link(page, item)}</li>" for item in catalog[group])
        anchor = f"section-{group}"
        groups.append(
            f'<section class="tile tile-{group}" id="{anchor}"><div class="tile-icon">{icon(graphic)}</div>'
            f'<h3>{title}</h3><p>{intro}</p><ul>{links}</ul></section>'
        )

    by_name = {item.file.stem: item for item in catalog["user"]}
    shortcuts = []
    for slug, label in [
        ("start", "Установить и выбрать группу"),
        ("home-schedule", "Найти пары и замены"),
        ("notifications-widgets", "Добавить виджет"),
        ("settings-data", "Перенести записи"),
    ]:
        if slug in by_name:
            target = escape(relative(page, by_name[slug]))
            shortcuts.append(f'<a class="shortcut" href="{target}"><span>{label}</span>{icon("arrow")}</a>')
    quick = relative(page, by_name["start"]) if "start" in by_name else f"{REPO}/releases"
    atlas = next((item for item in catalog["reference"] if item.file.stem == "screen-atlas"), None)
    atlas_link = f'<a class="secondary-button" href="{escape(relative(page, atlas))}">Атлас экранов</a>' if atlas else ""
    return (
        '<section class="home-intro hero" aria-labelledby="home-title"><div class="hero-copy">'
        f'<h1 id="home-title">{escape(page.title)}</h1><p>{escape(page.summary)}</p>'
        f'<a class="primary-button" href="{quick}">Настроить Journal {icon("arrow")}</a>' + atlas_link +
        '</div><img class="home-art" src="assets/figures/journal-cover-expressive.svg" '
        'alt="" width="720" height="610" decoding="async"></section>'
        '<section id="browse" class="home-directory" aria-labelledby="directory-title">'
        '<section class="home-shortcuts" aria-labelledby="quick-title"><h2 id="quick-title">Что хотите сделать?</h2>'
        '<div class="shortcut-list">' + "".join(shortcuts) + '</div></section>'
        '<h2 id="directory-title" class="directory-title">Вся документация</h2><div class="grid">' + "".join(groups) +
        '</div></section>'
    )


def pagination(page: Page, neighbors: list[Page]) -> str:
    at = neighbors.index(page)
    links = []
    for offset, label, style in [(-1, "Предыдущая статья", "previous"), (1, "Следующая статья", "next")]:
        if 0 <= at + offset < len(neighbors):
            target = neighbors[at + offset]
            title = escape(target.title)
            href = escape(relative(page, target))
            rel = "prev" if offset < 0 else "next"
            links.append(f'<a class="pagination-link {style}" rel="{rel}" href="{href}"><small>{label}</small><strong>{title}</strong></a>')
    if not links:
        return ""
    return '<nav class="article-pagination" aria-label="Соседние статьи">' + "".join(links) + "</nav>"


class PageAudit(HTMLParser):
    def __init__(self) -> None:
        super().__init__()
        self.ids: set[str] = set()
        self.urls: list[str] = []
        self.h1 = 0

    def handle_starttag(self, tag, attrs) -> None:
        self.h1 += tag == "h1"
        values = dict(attrs)
        ident = values.get("id")
        if ident:
            if ident in self.ids:
                raise ValueError(f"duplicate HTML id {ident}")
            self.ids.add(ident)
        self.urls.extend(values[k] for k in ("href", "src") if values.get(k))


def audit(output: Path) -> None:
    audits: dict[Path, PageAudit] = {}
    for path in output.rglob("*.html"):
        data = PageAudit()
        data.feed(path.read_text(encoding="utf-8"))
        if data.h1 != 1:
            raise ValueError(f"{path}: expected exactly one H1")
        audits[path] = data
    for page, data in audits.items():
        for link in data.urls:
            url = urlsplit(link)
            if url.netloc or url.scheme:
                continue
            target = (page.parent / unquote(url.path)).resolve() if url.path else page
            if target.is_dir():
                target /= "index.html"
            if not target.is_relative_to(output) or not target.is_file():
                raise ValueError(f"{page}: broken site URL {link}")
            if url.fragment and (target not in audits or unquote(url.fragment) not in audits[target].ids):
                raise ValueError(f"{page}: broken anchor {link}")


def capture_manifest() -> dict:
    file = SITE / "assets/figures/capture-provenance.json"
    return json.loads(file.read_text(encoding="utf-8"))


def screen_atlas(root: str, manifest: dict, housings: dict[str, dict]) -> str:
    pieces = ['<nav class="atlas-jump" aria-label="Группы кадров">'
              '<a href="#atlas-app-frames">Экраны приложения</a>'
              '<a href="#atlas-widget-frames">Виджеты</a></nav>']
    kinds = {
        "device-capture": "Кадр из симулятора или эмулятора",
        "flutter-qa": "Кадр тестового запуска Flutter",
        "widget-render": "Нативный тестовый рендер, не снимок рабочего стола",
    }
    for key, prefix, heading in (
        ("app_frames", "app", "Экраны приложения"),
        ("widget_frames", "widget", "Виджеты"),
    ):
        anchor = key.replace("_", "-")
        pieces.append(f'<section class="atlas-section" id="atlas-{anchor}"><h2>{heading}</h2><div class="visual-grid atlas-grid">')
        for entry in manifest[key]:
            title = entry.get("title") or entry.get("penpot_label") or entry["file"]
            version = entry.get("version") or manifest[f"{prefix}_capture_version"]
            themes = {"light": "Светлая тема", "dark": "Тёмная тема", "motion": "Движение"}
            details = [version, entry.get("platform"), themes.get(entry.get("theme")), kinds.get(entry.get("kind"))]
            label = " · ".join(str(value) for value in details if value)
            text = escape(title)
            source = root + "assets/figures/" + quote(entry["file"])
            src = escape(source, quote=True)
            housing = housings.get(entry["file"])
            preview = escape(mockup_preview(source, housing), quote=True)
            frame = f' data-device-housing="{escape(housing["model"], quote=True)}"' if housing else ""
            run = entry.get("source_run")
            reference = entry.get("source_reference")
            provenance_link = ""
            if type(run) is int and run > 0:
                provenance_link = f' <a href="{REPO}/actions/runs/{run}">Источник кадра</a>'
            elif isinstance(reference, str) and reference.startswith(REPO + "/blob/"):
                provenance_link = f' <a href="{escape(reference, quote=True)}">Об архиве кадров</a>'
            w, h = (housing["width"], housing["height"]) if housing else (entry["width"], entry["height"])
            pieces.append(
                f'<figure class="doc-figure capture atlas-figure"{frame}><a href="{src}" aria-label="Открыть исходный кадр: {text}">'
                f'<img src="{preview}" alt="{text}" width="{w}" height="{h}" loading="lazy" decoding="async"></a>'
                f'<figcaption><strong>{text}</strong><span>{escape(label)}</span>{provenance_link}</figcaption></figure>'
            )
        pieces.append("</div></section>")
    return "".join(pieces)



def figure_dimensions(manifest: dict | None = None) -> dict[str, tuple[int, int]]:
    folder = SITE / "assets/figures"
    if manifest is None:
        manifest = capture_manifest()
    dimensions = {}
    entries = manifest["app_frames"] + manifest["widget_frames"]
    for entry in entries:
        name = entry["file"]
        path = folder / name
        if not path.is_file() or path.parent != folder or name in dimensions:
            raise ValueError(f"invalid capture manifest entry: {name}")
        if hashlib.sha256(path.read_bytes()).hexdigest() != entry["sha256"]:
            raise ValueError(f"capture does not match manifest: {name}")
        width, height = entry["width"], entry["height"]
        if not isinstance(width, int) or not isinstance(height, int) or min(width, height) <= 0:
            raise ValueError(f"invalid dimensions for {name}")
        dimensions[name] = (width, height)
    for path in folder.glob("*.svg"):
        tree = ElementTree.parse(path).getroot()
        _, _, width, height = tree.attrib["viewBox"].split()
        dimensions[path.name] = (int(float(width)), int(float(height)))
    return dimensions


def public_doc_version(source_version: str) -> str:
    """Public version without the local pubspec build suffix."""
    return source_version.split("+", 1)[0]


def build(output: Path) -> None:
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    version = re.search(r"^version:\s*(\S+)", (ROOT / "pubspec.yaml").read_text(), re.M)[1]
    home = read_page(HANDBOOK / "README.md", "")
    catalog = {}
    for group in GROUPS:
        files = sorted((HANDBOOK / group).glob("*.md"), key=lambda p: (ORDER.get(p.stem, 100), p.stem))
        catalog[group] = [read_page(p, group) for p in files]
    assembled = [home] + [item for section in catalog.values() for item in section]
    unexpected = set(HANDBOOK.rglob("*.md")) - {p.file for p in assembled}
    if unexpected:
        raise ValueError("unplaced handbook pages: " + ", ".join(sorted(str(x.relative_to(ROOT)) for x in unexpected)))
    pages = {p.file: p for p in assembled}
    template = Template((SITE / "shell.html").read_text())
    output.mkdir(parents=True, exist_ok=True)
    (output / ".nojekyll").touch()
    shutil.copytree(SITE / "assets", output / "assets", dirs_exist_ok=True)
    shutil.copy2(ROOT / "assets/fonts/RobotoFlex.ttf", output / "assets/roboto-flex.ttf")
    graphify = publish_graphify(ROOT, output, revision, strict=os.environ.get("JOURNAL_DOCS_GRAPH_STRICT") == "1")
    search = []
    manifest = capture_manifest()
    dimensions = figure_dimensions(manifest)
    housings = publish_capture_housings(output, manifest)
    for page in assembled:
        rewrite(page, pages, revision, dimensions)
        root = relative(page, home)
        menu_control = ('<button class="icon-button menu-button" type="button" data-menu-toggle '
                        'aria-controls="journal-navigation" aria-expanded="false" aria-label="Меню документации">'
                        + icon("menu") + '</button>')
        rail = '<nav class="rail" id="journal-navigation" aria-label="Разделы документации">' + nav(page, home, catalog) + '</nav>'
        if page == home:
            body_class = ' class="home-page"'
            menu_control += ('<a class="icon-button menu-fallback" href="#journal-navigation" '
                             'aria-label="Разделы документации">' + icon("menu") + '</a>')
            body = ('<div class="layout home-layout">' + rail
                    + '<main id="content" class="content home-main" tabindex="-1">'
                    + homepage(page, catalog) + '</main></div>')
        else:
            body_class = ""
            group_title = GROUPS[page.group][0]
            breadcrumb = f'<p class="breadcrumb"><a href="{root}">Документация</a> / <a href="{root}#section-{page.group}">{group_title}</a></p>'
            repo_link = link_at_source(page, revision)
            contents = article_html(page, housings)
            if page.file.stem == "screen-atlas" and page.group == "reference":
                contents += screen_atlas(root, manifest, housings)
                page.headings.extend([(2, "Экраны приложения", "atlas-app-frames"),
                                      (2, "Виджеты", "atlas-widget-frames")])
            if page.file == HANDBOOK / "reference/repository-map.md":
                intro, end, guide = contents.partition("</p>")
                if not end:
                    raise ValueError("Repository map needs its introduction before the folder map")
                contents = (intro + end + repository_map_markup(ROOT, revision, REPO) + guide
                            + f'<link rel="stylesheet" href="{escape(root)}assets/repository-map.css?v={revision[:12]}">')
                page.headings.insert(0, (2, "Карта папок и файлов", "repository-structure"))
                contents += graphify_markup(root, REPO, graphify)
                page.headings.append((2, "Полный граф Graphify", "graphify-title"))
                contents += dependency_graph_markup(ROOT, revision, REPO)
                page.headings.append((2, "Граф зависимостей Dart", "dependency-graph-title"))
            main = breadcrumb + '<article class="prose">' + contents + "</article>"
            main += f'<div class="article-source"><a href="{repo_link}">Читать исходник на GitHub {icon("arrow")}</a></div>'
            main += pagination(page, catalog[page.group])
            body = ('<div class="layout">' + rail + '<main class="content" id="content" tabindex="-1">'
                    + main + '</main>' + toc(page) + '</div>')
            for part in page.excerpts:
                words = " ".join(part["body"].split())
                if not words and not part["heading"]:
                    continue
                search.append({
                    "title": page.title + (f" · {part['heading']}" if part["heading"] else ""),
                    "url": page.url + ("#" + quote(part["anchor"]) if part["anchor"] else ""),
                    "section": group_title, "summary": words[:170] or page.summary,
                    "body": words,
                })
        path = output / page.output
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(template.substitute(
            root=escape(root), description=escape(page.summary), title=escape(page.title if page == home else f"{page.title} · Journal"),
            menu_control=menu_control, search_icon=icon("search"), theme_icon=icon("theme"),
            body=body, body_class=body_class, version=escape(public_doc_version(version)), repository=REPO,
            source=link_at_source(page, revision), site_rev=revision[:12],
        ), encoding="utf-8")
    (output / "search-index.json").write_text(json.dumps(search, ensure_ascii=False, separators=(",", ":"))+"\n", encoding="utf-8")
    audit(output)
    print(f"Journal docs: {len(assembled)} pages, {len(search)} search entries, {version} ({revision[:7]})")


def link_at_source(page: Page, revision: str) -> str:
    return escape(source_url(page.file, revision), quote=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, help="directory for generated static site")
    parser.add_argument("--check", action="store_true", help="build and validate using a temporary directory if --output is absent")
    args = parser.parse_args()
    if args.output:
        output = args.output.resolve()
        if output.exists() and any(output.iterdir()):
            parser.error("--output must be an empty directory")
        build(output)
    elif args.check:
        with tempfile.TemporaryDirectory(prefix="journal-docs-") as tmp:
            build(Path(tmp))
    else:
        parser.error("specify --output or --check")


if __name__ == "__main__":
    main()
