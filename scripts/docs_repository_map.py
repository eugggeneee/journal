"""Render a folder map from the exact published Git tree, not a copied file list."""
from html import escape
from pathlib import Path, PurePosixPath
import re
import subprocess
from urllib.parse import quote

REPO_AREAS = (
    ("lib", "Приложение", "Flutter: экраны, состояние, данные и учебная логика.", "app",
     ("core", "data", "logic", "ui", "main.dart")),
    ("scripts", "Инструменты", "Сборка, нативные ресурсы, виджеты, съёмка и выпуск.", "tools",
     ("project", "widgets", "icons", "screenshots", "acceptance", "release")),
    ("test", "Проверки", "Поведение приложения, интерфейс, тестовые данные и проверки репозитория.", "test",
     ("data", "logic", "ui", "project", "fixtures")),
    ("docs", "Документация и дизайн", "Руководство, сайт, правила и артефакты дизайна.", "docs",
     ("handbook", "site", "designs", "screenshots")),
    (".github", "Автоматизация GitHub", "Рабочие процессы, шаблоны и заметки к выпускам.", "automation",
     ("workflows", "releases", "ISSUE_TEMPLATE")),
    ("assets", "Ресурсы", "Шрифты, иконки и исходные данные для виджетов.", "assets",
     ("fonts", "icons", "widgets")),
    ("graphify", "Снимок графа", "Проверяемый архив зависимостей со своим манифестом.", "graph",
     ("manifest.json", "graph.json.gz", "REPORT.md", "README.md")),
)


def tracked_paths(root: Path, revision: str) -> set[str]:
    if not re.fullmatch(r"[a-f0-9]{40}", revision):
        raise ValueError("The repository map expects a full Git revision")
    payload = subprocess.check_output(["git", "ls-tree", "-r", "--name-only", "-z", revision], cwd=root)
    return {path.decode("utf-8") for path in payload.split(b"\0") if path}


def repository_map_markup(root: Path, revision: str, repository: str) -> str:
    paths = tracked_paths(root, revision)

    def link(path: str, directory: bool, label: str | None = None) -> str:
        url = f"{repository}/{'tree' if directory else 'blob'}/{revision}/{quote(path, safe='/')}"
        code = escape(label or path)
        return f'<a href="{escape(url, quote=True)}"><code>{code}</code></a>'

    out = [
        '<nav class="repo-jump" aria-label="Обзоры репозитория">',
        '<a href="#repository-structure">Папки и файлы</a>',
        '<a href="#graphify-title">Полный Graphify</a>',
        '<a href="#dependency-graph-title">Связи Dart</a></nav>',
        '<section class="repo-structure" aria-labelledby="repository-structure">',
        '<h2 id="repository-structure">Карта папок и файлов</h2>',
        f'<p>Структура из опубликованного коммита <code>{revision[:12]}</code>. '
        f'Всего отслеживаемых путей: {len(paths)}. Пути открываются в GitHub на этом же коммите.</p>',
        '<div class="repo-tree">',
    ]
    for directory, title, caption, area, examples in REPO_AREAS:
        members = {path for path in paths if path.startswith(directory + "/")}
        if not members:
            continue
        direct = {PurePosixPath(path).relative_to(directory).parts[0] for path in members}
        ordered = [name for name in examples if name in direct]
        remaining = sorted(direct - set(ordered), key=str.casefold)
        visible = (ordered + remaining)[:8]
        key = area + "-repo"
        out.append(
            f'<section class="repo-card repo-{area}" aria-labelledby="{key}">'
            f'<div class="repo-card-label">{link(directory, True, directory + "/")} '
            f'<span class="repo-count" aria-label="Отслеживаемых путей: {len(members)}">{len(members)}</span></div>'
            f'<h3 id="{key}">{title}</h3><p>{caption}</p><ul>'
        )
        for name in visible:
            target = f"{directory}/{name}"
            folder = target not in members
            out.append(f'<li>{link(target, folder, name + ("/" if folder else ""))}</li>')
        out.append("</ul>")
        if len(visible) < len(direct):
            out.append(f'<p class="repo-more">Ещё элементов на первом уровне: {len(direct) - len(visible)}.</p>')
        out.append("</section>")

    config = [p for p in ("README.md", "AGENTS.md", "CONTRIBUTING.md", "pubspec.yaml", "pubspec.lock", ".fvmrc", "LICENSE")
              if p in paths]
    if config:
        out.append('<section class="repo-card repo-config" aria-labelledby="root-repo">'
                   '<div class="repo-card-label"><code>/</code></div>'
                   '<h3 id="root-repo">Корень проекта</h3><p>Описание, правила работы, версия Flutter и зависимости.</p><ul>')
        out.extend(f'<li>{link(name, False)}</li>' for name in config)
        out.append("</ul></section>")
    return "".join(out) + "</div></section>"
