#!/usr/bin/env python3
"""Build Journal's GitHub Pages handbook from tracked Markdown and code refs."""
from __future__ import annotations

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
    "generated": 10, "maintenance": 50,
}
ICON = {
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


def article_html(page: Page) -> str:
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
            url = escape(img.attrGet("src"), quote=True)
            desc = escape(inline_plain(img), quote=True)
            caption = escape(img.attrGet("title") or inline_plain(img))
            diagram = " diagram" if url.endswith(".svg") else " capture"
            width, height = img.attrGet("width"), img.attrGet("height")
            size = f' width="{width}" height="{height}"' if width and height else ""
            result.append(f'<figure class="doc-figure{diagram}"><a href="{url}"><img src="{url}" alt="{desc}"{size} loading="lazy" decoding="async"></a><figcaption>{caption}</figcaption></figure>')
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
    pieces = [f'<div class="rail-home">{page_link(page, home)}</div>']
    for group, (title, _, _) in GROUPS.items():
        if not catalog[group]:
            continue
        pieces.append(f'<section class="rail-group"><h2>{escape(title)}</h2>')
        pieces += [page_link(page, item) for item in catalog[group]]
        pieces.append("</section>")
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
    section_nav = []
    for group, (title, intro, graphic) in GROUPS.items():
        if not catalog[group]:
            continue
        links = "".join(f"<li>{page_link(page, item)}</li>" for item in catalog[group])
        anchor = f"section-{group}"
        section_nav.append(f'<a href="#{anchor}">{title}</a>')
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
    return (
        '<main id="content" class="home-main" tabindex="-1">'
        '<section class="home-intro"><section class="hero" aria-labelledby="home-title"><div class="hero-copy">'
        f'<h1 id="home-title">{escape(page.title)}</h1><p>{escape(page.summary)}</p>'
        f'<a class="primary-button" href="{quick}">Настроить Journal {icon("arrow")}</a>'
        '</div><a class="hero-jump" href="#browse">Все разделы '
        '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" '
        'stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
        '<path d="M12 5v14m-6-6 6 6 6-6"/></svg></a></section></section>'
        '<div class="layout home-directory" id="browse" tabindex="-1">'
        '<nav class="rail directory-rail" aria-label="Темы документации"><h2>Разделы</h2>'
        + "".join(section_nav) + f'<a href="{REPO}/releases">Выпуски на GitHub</a>'
        '</nav><div class="content">'
        '<section class="home-shortcuts" aria-labelledby="quick-title"><h2 id="quick-title">Что хотите сделать?</h2>'
        '<div class="shortcut-list">' + "".join(shortcuts) + '</div></section>'
        '<h2 class="directory-title">Вся документация</h2><div class="grid">' + "".join(groups) +
        '</div></div></div></main>'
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


def figure_dimensions() -> dict[str, tuple[int, int]]:
    folder = SITE / "assets/figures"
    manifest = json.loads((folder / "capture-provenance.json").read_text(encoding="utf-8"))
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
    shutil.copy2(ROOT / "docs/altstore-icon.png", output / "assets/journal.png")
    shutil.copy2(ROOT / "assets/fonts/RobotoFlex.ttf", output / "assets/roboto-flex.ttf")
    search = []
    dimensions = figure_dimensions()
    for page in assembled:
        rewrite(page, pages, revision, dimensions)
        root = relative(page, home)
        if page == home:
            body_class = ' class="home-page"'
            menu_control = f'<a class="icon-button menu-button" href="#browse" aria-label="Все разделы">{icon("menu")}</a>'
            body = homepage(page, catalog)
        else:
            body_class = ""
            menu_control = ('<button class="icon-button menu-button" type="button" data-menu-toggle '
                            'aria-controls="journal-navigation" aria-expanded="false" aria-label="Открыть навигацию">'
                            + icon("menu") + '</button>')
            group_title = GROUPS[page.group][0]
            breadcrumb = f'<p class="breadcrumb"><a href="{root}">Документация</a> / <a href="{root}#section-{page.group}">{group_title}</a></p>'
            repo_link = link_at_source(page, revision)
            main = breadcrumb + '<article class="prose">' + article_html(page) + "</article>"
            main += f'<div class="article-source"><a href="{repo_link}">Читать исходник на GitHub {icon("arrow")}</a></div>'
            main += pagination(page, catalog[page.group])
            body = ('<div class="layout"><nav class="rail" id="journal-navigation" aria-label="Разделы документации">'
                    + nav(page, home, catalog) + '</nav><main class="content" id="content" tabindex="-1">'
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
            body=body, body_class=body_class, version=escape(version), repository=REPO,
            source=link_at_source(page, revision),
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
