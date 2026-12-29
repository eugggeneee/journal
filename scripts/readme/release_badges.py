"""Обновляет плашки релизов README."""
from __future__ import annotations

import argparse
import json
import os
import re
from pathlib import Path
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[2]
START = '<!-- release-badges:start -->'
END = '<!-- release-badges:end -->'
STABLE = re.compile(r'v[0-9]+\.[0-9]+\.[0-9]+(?:\.a[1-9][0-9]*)?')
BETA = re.compile(r'v([0-9]+)\.([0-9]+)\.([0-9]+)-beta\.([1-9][0-9]*)')
MAX_BADGE_WIDTH = 250
GLYPH_ADVANCE = 8  # conservative bound for an 11.8 px monospace glyph
CAPSULE_PADDING = 16
SIDE_MARGIN = 10
ROW_HEIGHT = 14
COMPACT_HEIGHT = 44
CAPSULE_START = {'stable': 128, 'beta': 84}
CAPSULE_MIN = {'stable': 50, 'beta': 106}
BASE_GLYPHS = {'stable': 5, 'beta': 13}
LABELS = {'stable': 'Стабильная', 'beta': 'Бета'}
TITLES = {'stable': 'Стабильная версия', 'beta': 'Бета-версия'}
# Material gradient endpoints, label; insert endpoints, version/glyph; diffuse shadow.
COLOR_KEYS = ('top', 'bottom', 'ink', 'captop', 'capbottom', 'capink', 'shadow')
PALETTES = {
    'stable': (
        ('#626eaa', '#3e4c87', '#ffffff', '#edf0ff', '#cbd5f7', '#243365', '#29366b'),
        ('#c9d0ff', '#a5b2ed', '#202c60', '#4b5c9d', '#33457d', '#f4f5ff', '#29366b'),
    ),
    'beta': (
        ('#eef0ff', '#dce1f6', '#303a65', '#d9e1ff', '#bcc8ef', '#243562', '#8795c8'),
        ('#414c76', '#2b3354', '#f1f3ff', '#53659b', '#425385', '#f3f5ff', '#141a31'),
    ),
}
ICONS = {
    'stable': 'M0-6V2M-3.5-1.6L0 2l3.5-3.6M-5 3.2v2.6H5V3.2',
    'beta': 'M-2.7-6h5.4M-1.5-6v3.8L-5.3 4.7A1.1 1.1 0 0 0-4.3 6h8.6a1.1 1.1 0 0 0 1-1.3L1.5-2.2V-6M-3 1.8h6',
}
FONT_LABEL = 'Arial,Helvetica,sans-serif'
FONT_VERSION = 'SFMono-Regular,Consolas,Liberation Mono,monospace'
DEFS = '''<defs>
 <linearGradient id="material" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="var(--top)"/><stop offset="1" stop-color="var(--bottom)"/></linearGradient>
 <linearGradient id="insert" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="var(--captop)"/><stop offset="1" stop-color="var(--capbottom)"/></linearGradient>
 <filter id="lift" x="-20%" y="-20%" width="140%" height="145%"><feDropShadow dx="0" dy="1.2" stdDeviation="1.4" flood-color="var(--shadow)" flood-opacity=".19"/></filter>
 </defs>'''
MEDALLION = 'M 17 6 H 25 Q36 6 36 17 V27 Q36 38 25 38 H17 Q6 38 6 27 V17 Q6 6 17 6Z'


def published(release: dict, *, beta: bool) -> bool:
    return release.get('draft') is False and release.get('prerelease') is beta


def stable_tag(release: dict) -> str:
    tag = release.get('tag_name', '')
    if published(release, beta=False) and STABLE.fullmatch(tag):
        return tag
    raise ValueError('Не найден опубликованный стабильный релиз Journal')


def beta_tag(releases) -> str:
    tags = {}
    for release in releases:
        tag = release.get('tag_name', '')
        match = BETA.fullmatch(tag)
        if match and published(release, beta=True):
            digits = [part.lstrip('0') or '0' for part in match.groups()]
            key = tuple((len(part), part) for part in digits)
            tags[key] = tag
    if not tags:
        raise ValueError('Не найдена опубликованная бета Journal')
    return tags[max(tags)]


def fetch_versions(repository: str, token: str = '') -> tuple[str, str]:
    if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_.-]+', repository):
        raise ValueError('Неверное имя репозитория')
    api = 'https://api.github.com/repos/' + repository + '/releases'
    headers = {'Accept': 'application/vnd.github+json', 'User-Agent': 'Journal-release-badges'}
    if token:
        headers['Authorization'] = 'Bearer ' + token

    def get(suffix: str):
        with urlopen(Request(api + suffix, headers=headers), timeout=30) as response:
            return json.load(response)

    def releases():
        page = 1
        while True:
            batch = get(f'?per_page=100&page={page}')
            if not isinstance(batch, list):
                raise ValueError('Не удалось прочитать список релизов')
            yield from batch
            if len(batch) < 100:
                return
            page += 1

    return stable_tag(get('/latest')), beta_tag(releases())


def validated(tag: str, channel: str) -> str:
    if not (STABLE if channel == 'stable' else BETA).fullmatch(tag):
        raise ValueError('Недопустимый тег релиза: ' + tag)
    return tag[1:]


def capsule_width(channel: str, version: str) -> int:
    # Keep the owner-approved proportions for ordinary tags; extend for longer ones.
    return CAPSULE_MIN[channel] + GLYPH_ADVANCE * max(0, len(version) - BASE_GLYPHS[channel])


def compact_width(channel: str, version: str) -> int:
    return CAPSULE_START[channel] + capsule_width(channel, version) + 6


def chunks(version: str, capacity: int):
    # Prefer a separator near the right edge. A longer numeric component
    # still wraps at capacity, without dropping or inserting any character.
    while len(version) > capacity:
        head = version[:capacity]
        split = max(head.rfind('.'), head.rfind('-')) + 1
        if split <= capacity * 2 // 3:
            split = capacity
        yield version[:split]
        version = version[split:]
    yield version


def svg(channel: str, tag: str) -> str:
    version = validated(tag, channel)
    label = LABELS[channel]
    capsule_w = capsule_width(channel, version)
    x = CAPSULE_START[channel]
    w = compact_width(channel, version)
    h = COMPACT_HEIGHT
    wrapped = w > MAX_BADGE_WIDTH

    def colors(palette):
        return ';'.join(f'--{name}:{value}' for name, value in zip(COLOR_KEYS, palette))

    def text(content, x, y, *, version_text=False, anchor='start'):
        fill = 'capink' if version_text else 'ink'
        font = FONT_VERSION if version_text else FONT_LABEL
        return (f'<text x="{x}" y="{y}" fill="var(--{fill})" font-family="{font}" '
                f'font-size="11.8" font-weight="700" text-anchor="{anchor}" '
                f'letter-spacing="0">{content}</text>')

    if wrapped:
        capacity = (MAX_BADGE_WIDTH - 2 * SIDE_MARGIN - CAPSULE_PADDING) // GLYPH_ADVANCE
        rows = list(chunks(version, capacity))
        x = SIDE_MARGIN
        w = max(184, CAPSULE_PADDING + GLYPH_ADVANCE * max(map(len, rows)) + 2 * SIDE_MARGIN)
        capsule_w = w - 2 * SIDE_MARGIN
        h = 58 + ROW_HEIGHT * len(rows)
        capsule = (f'<rect x="{x}" y="43" width="{capsule_w}" height="{8 + ROW_HEIGHT * len(rows)}" '
                   'rx="9" fill="url(#insert)" filter="url(#lift)"/>')
        middle = x + capsule_w / 2
        spans = ''.join(f'<tspan x="{middle}" y="{56 + ROW_HEIGHT * i}">{row}</tspan>'
                        for i, row in enumerate(rows))
        number = text(spans, middle, 56, version_text=True, anchor='middle')
        surface = f'<rect x="1" y="1" width="{w - 2}" height="{h - 2}" rx="17" fill="url(#material)"/>'
    else:
        capsule = (f'<rect x="{x}" y="10" width="{capsule_w}" height="24" rx="9" '
                   'fill="url(#insert)" filter="url(#lift)"/>')
        number = text(version, x + capsule_w / 2, 26, version_text=True, anchor='middle')
        shell = (f'M 17 1 H {w - 17} Q {w - 1} 1 {w - 1} 17 V 27 Q {w - 1} 43 {w - 17} 43 '
                 'H17 Q1 43 1 27 V17 Q1 1 17 1Z')
        surface = f'<path d="{shell}" fill="url(#material)"/>'
    style = (f':root{{{colors(PALETTES[channel][0])}}}'
             f'@media(prefers-color-scheme:dark){{:root{{{colors(PALETTES[channel][1])}}}}}')
    medallion = f'<path d="{MEDALLION}" fill="url(#insert)" filter="url(#lift)"/>'
    # The only stroke is the functional glyph. No outlines on the material surfaces.
    icon = (f'<g transform="translate(21 22)"><path d="{ICONS[channel]}" stroke="var(--capink)" '
            'fill="none" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></g>')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}" '
            f'role="img" aria-labelledby="badge-title"><title id="badge-title">{TITLES[channel]} {version}</title>'
            f'<style>{style}</style>{DEFS}{surface}{medallion}{icon}{text(label, 42, 26)}{capsule}{number}</svg>\n')


def readme_block(repository: str, tags: dict[str, str]) -> str:
    lines = [START, '<p>']
    versions = {channel: validated(tag, channel) for channel, tag in tags.items()}
    stack = any(compact_width(channel, version) > MAX_BADGE_WIDTH for channel, version in versions.items())
    for i, (channel, tag) in enumerate(tags.items()):
        if i and stack:
            lines.append('  <br>')
        version = versions[channel]
        name = 'Стабильная версия' if channel == 'stable' else 'Бета-версия'
        lines.append(f'  <a href="https://github.com/{repository}/releases/tag/{tag}"><img src="assets/readme/{channel}.svg" alt="{name} {version}"></a>')
    return '\n'.join([*lines, '</p>', END])


def render(root: Path, repository: str, stable: str, beta: str) -> None:
    tags = {'stable': stable, 'beta': beta}
    readme = root / 'README.md'
    body = readme.read_text(encoding='utf-8')
    if body.count(START) != 1 or body.count(END) != 1 or body.index(START) >= body.index(END):
        raise ValueError('Не найдены однозначные границы плашек README')
    block = readme_block(repository, tags)
    new = body[:body.index(START)] + block + body[body.index(END) + len(END):]
    directory = root / 'assets/readme'
    directory.mkdir(parents=True, exist_ok=True)
    for channel, tag in tags.items():
        (directory / f'{channel}.svg').write_text(svg(channel, tag), encoding='utf-8')
    readme.write_text(new, encoding='utf-8')


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--stable', help='Стабильный тег для локального предпросмотра')
    parser.add_argument('--beta', help='Бета-тег для локального предпросмотра')
    args = parser.parse_args()
    repository = os.environ.get('GITHUB_REPOSITORY', 'eugggeneee/journal')
    if (args.stable is None) != (args.beta is None):
        parser.error('Укажите оба тега либо не указывайте ни одного')
    versions = ((args.stable, args.beta) if args.stable is not None
                else fetch_versions(repository, os.environ.get('GH_TOKEN', '')))
    render(ROOT, repository, *versions)


if __name__ == '__main__':
    main()
