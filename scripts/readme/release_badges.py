"""Обновляет плашки релизов README и сохраняет ссылку на сайт Journal."""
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
GLYPH_ADVANCE = 7
CAPSULE_PADDING = 16
SIDE_MARGIN = 10
ROW_HEIGHT = 14
CAPSULE_START = {'stable': 109, 'beta': 64}
LABELS = {'stable': 'Стабильная', 'beta': 'Бета'}
# surface, label, version background, version text, medallion, icon
PALETTES = {
    'stable': (
        ('#46558F', '#FFFFFF', '#D6DEFF', '#1E2D63', '#D6DEFF', '#26366C'),
        ('#B8C3FF', '#1D2A60', '#DDE3FF', '#212E68', '#35437D', '#F3F4FF'),
    ),
    'beta': (
        ('#E4E8FA', '#29375F', '#CFD7F7', '#25335D', '#CED7FA', '#263761'),
        ('#30395E', '#EEF0FF', '#48557F', '#FFFFFF', '#515E93', '#FFFFFF'),
    ),
}
ICONS = {
    'stable': 'M0-5v7m-2.7-2.7L0 2l2.7-2.7M-4.1 3.2v2.1h8.2V3.2',
    'beta': 'M-2-5h4M-1.25-5v3L-4.4 3.8A.9.9 0 0 0-3.6 5h7.2a.9.9 0 0 0 .8-1.2L1.25-2v-3M-2.55 1.65h5.1',
}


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


def compact_width(channel: str, version: str) -> int:
    return CAPSULE_START[channel] + CAPSULE_PADDING + GLYPH_ADVANCE * len(version) + SIDE_MARGIN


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
    # Each version glyph is at most 6.7 px at 11 px monospace. Round to integer bounds.
    capsule_w = CAPSULE_PADDING + GLYPH_ADVANCE * len(version)
    capsule_x = CAPSULE_START[channel]
    w = compact_width(channel, version)
    h = 34
    wrapped = w > MAX_BADGE_WIDTH
    if wrapped:
        capacity = (MAX_BADGE_WIDTH - 2 * SIDE_MARGIN - CAPSULE_PADDING) // GLYPH_ADVANCE
        rows = list(chunks(version, capacity))
        capsule_x = SIDE_MARGIN
        capsule_w = max(150, CAPSULE_PADDING + GLYPH_ADVANCE * max(map(len, rows)))
        w = capsule_w + 2 * SIDE_MARGIN
        h = 49 + ROW_HEIGHT * len(rows)
        capsule = f'<rect class="capsule" x="{capsule_x}" y="33" width="{capsule_w}" height="{8 + ROW_HEIGHT * len(rows)}" rx="8"/>'
        text_x = capsule_x + 8
        spans = ''.join(f'<tspan x="{text_x}" y="{47 + ROW_HEIGHT * i}">{row}</tspan>'
                        for i, row in enumerate(rows))
        number = f'<text class="version">{spans}</text>'
    else:
        capsule = f'<rect class="capsule" x="{capsule_x}" y="7" width="{capsule_w}" height="20" rx="8"/>'
        number = f'<text class="version" x="{capsule_x + capsule_w / 2:g}" y="21" text-anchor="middle">{version}</text>'
    xend = w - 1
    colors = ('surface', 'label', 'capsule', 'version', 'medallion', 'icon')

    def css(palette):
        return ' '.join(f'.{name} {{ fill: {value}; }}' if name != 'icon'
                        else f'.{name} {{ stroke: {value}; }}'
                        for name, value in zip(colors, palette))

    shell = (
        f'M17 1h{xend - 27}q10 0 10 10v12q0 10-10 10H17a16 16 0 0 1 0-32Z'
        if channel == 'stable' else
        f'M15 1h{xend - 32}a16 16 0 0 1 0 32H15Q1 33 1 19v-4Q1 1 15 1Z'
    )
    surface = (f'<rect class="surface" x="1" y="1" width="{w - 2}" height="{h - 2}" rx="15"/>'
               if wrapped else f'<path class="surface" d="{shell}"/>')
    medallion = (
        'M13 6h7a8 8 0 0 1 8 8v6a8 8 0 0 1-8 8h-5a9 9 0 0 1-9-9v-6a7 7 0 0 1 7-7Z'
        if channel == 'stable' else
        'M17 6c3 0 4 2.5 6.1 3.8 2.8 1.6 5 2.9 5 6.4 0 3-2.3 4.1-3.7 6.4C23 25 22.2 28 18 28c-3.6 0-5.3-2.8-7.9-3.6-2.9-1-4.1-3-4.1-5.4 0-2.8 2-4.4 3-6.1C10.7 9.5 12.5 6 17 6Z'
    )
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}" role="img" aria-labelledby="badge-title">
  <title id="badge-title">{label}: {version}</title>
  <style>
    {css(PALETTES[channel][0])}
    .label {{ font: 700 11px Arial, 'Liberation Sans', sans-serif; }}
    .version {{ font: 700 11px 'DejaVu Sans Mono', 'Liberation Mono', monospace; }}
    .icon {{ fill: none; stroke-width: 1.5; stroke-linecap: round; stroke-linejoin: round; }}
    @media (prefers-color-scheme: dark) {{
      {css(PALETTES[channel][1])}
    }}
  </style>
  {surface}
  <path class="medallion" d="{medallion}"/>
  <path class="icon" transform="translate(17 17)" d="{ICONS[channel]}"/>
  <text class="label" x="35" y="21">{label}</text>
  {capsule}
  {number}
</svg>
'''


def readme_block(repository: str, tags: dict[str, str]) -> str:
    lines = [START, '<p>']
    versions = {channel: validated(tag, channel) for channel, tag in tags.items()}
    stack = any(compact_width(channel, version) > MAX_BADGE_WIDTH for channel, version in versions.items())
    for i, (channel, tag) in enumerate(tags.items()):
        if i and stack:
            lines.append('  <br>')
        version = versions[channel]
        name = 'Стабильная версия' if channel == 'stable' else 'Бета-версия'
        lines.append(f'  <a href="https://github.com/{repository}/releases/tag/{tag}"><img src="docs/readme/{channel}.svg" alt="{name} {version}"></a>')
    if repository.lower() == 'eugggeneee/journal':
        if stack:
            lines.append('  <br>')
        lines.append('  <a href="https://eugggeneee.github.io/journal/"><img src="docs/readme/website.svg" alt="Сайт Journal"></a>')
    return '\n'.join([*lines, '</p>', END])


def render(root: Path, repository: str, stable: str, beta: str) -> None:
    tags = {'stable': stable, 'beta': beta}
    readme = root / 'README.md'
    body = readme.read_text(encoding='utf-8')
    if body.count(START) != 1 or body.count(END) != 1 or body.index(START) >= body.index(END):
        raise ValueError('Не найдены однозначные границы плашек README')
    block = readme_block(repository, tags)
    new = body[:body.index(START)] + block + body[body.index(END) + len(END):]
    for channel, tag in tags.items():
        (root / f'docs/readme/{channel}.svg').write_text(svg(channel, tag), encoding='utf-8')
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
