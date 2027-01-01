"""Проверка и сборка iOS-галереи стабильного релиза Journal."""
from datetime import datetime, timezone
from tempfile import TemporaryDirectory
import subprocess
import hashlib
import json
import os
import re
import stat
import sys
from pathlib import Path

import readme_fan
from source_brand import source_logo
from gallery_spec import FINISHES, FRAMES, MODES, POSTERS, poster_path

SCENES = ('home-details date-picker schedule-menu teacher-schedule teacher-schedule-range teacher-schedule-picker rest-day-mark grade-journal absence-calendar absence-journal home-compact schedule lesson mark absence-quick whole-day grades subject grade-form '
          'absences absence-form tasks task-form settings appearance theme-picker layout schedule-settings '
          'group bells-week bells-sat bells-short bell-editor absence-settings behavior data '
          'welcome-3-ready weekend-strip weekend-strip-selected').split()
SCENES += ['intro-schedule', 'intro-records']
SCENE_COUNT = 65
from landscape_spec import (COMPACT_MODE, COMPACT_SCENES, FRAME_SOURCE, PROFILES,
                            compact_landscape_media, device as landscape_device)

LANDSCAPE = os.environ.get('LANDSCAPE') == 'true'
SCHEMA = 'gallery-v6-compact' if LANDSCAPE else 'gallery-v4'
FIXTURE = 'trade-0000-v2'


def record_build(output, tag, commit):
    sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'release'))
    from ipa_info import verified_info

    repo = 'eugggeneee/journal'
    release = json.loads(subprocess.check_output(['gh', 'api', f'repos/{repo}/releases/tags/{tag}']))
    filename = f'Journal-{tag}-ios.ipa'
    with TemporaryDirectory() as tmp:
        subprocess.run(['gh', 'release', 'download', tag, '--repo', repo, '--pattern', filename,
                        '--dir', tmp], check=True)
        _, info = verified_info(release, Path(tmp) / filename)
    record = {'version': tag[1:], 'buildNumber': str(info['CFBundleVersion']), 'commit': commit,
              'rebuiltAt': datetime.now(timezone.utc).isoformat(timespec='seconds')}
    path = output / 'build.json'
    path.write_text(json.dumps(record, indent=2) + '\n', encoding='utf-8', newline='\n')
    return digest(path)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def recipe_hashes(scenes):
    tool = Path(__file__).resolve().parent
    spec = hashlib.sha256()
    for file in [tool / 'pack.py', tool / 'readme_fan.py', tool / 'source_brand.py', tool / 'gallery_spec.py', tool / 'requirements.txt', tool / 'startup-layout.txt', tool / 'mockups.py', tool / 'journeys.py', tool / 'personalization.py', tool / 'frame_finishes.py', tool / 'record.py', tool / 'prepare.py', tool.parent / 'icons/artwork_palettes.json',
                 *(FRAMES / f'iphone-{finish}.png' for finish in MODES)]:
        data = file.read_bytes()
        if file.suffix == '.py':
            data = data.replace(b'\r\n', b'\n')
        spec.update(hashlib.sha256(data).digest())
    if LANDSCAPE:
        for file in [FRAME_SOURCE, *(tool / f for f in (
                'landscape.py', 'landscape_spec.py', 'landscape.dart.in', 'landscape-layout.txt', 'frame_orientation.py', 'rotate_device.py'))]:
            spec.update(hashlib.sha256(file.read_bytes().replace(b'\r\n', b'\n')).digest())
    spec.update(json.dumps(scenes).encode())
    fixture = (tool / 'scenes.dart.in').read_text(encoding='utf-8')
    return {'specSHA256': spec.hexdigest(), 'fixtureSHA256': hashlib.sha256(fixture.encode()).hexdigest()}


def names(ids):
    return sorted(SCENES + [f'home-{key}' for key in ids] + [f'welcome-{i}' for i in range(1, 5)])


def media_names(scenes, *, include_fan=True):
    kinds = ['raw', *(f'framed-{finish}' for finish in MODES)]
    return ({f'ios/{mode}/{scene}-{kind}.webp' for mode in MODES
             for scene in scenes for kind in kinds}
            | {f'frames/iphone-{finish}.png' for finish in FINISHES}
            | {poster_path(name, mode) for name in POSTERS for mode in MODES}
            | (compact_landscape_media() if LANDSCAPE else set())
            | (readme_fan.FILES if include_fan and os.environ.get('CHANNEL') == 'stable' else set()))


def all_devices():
    portrait = {'model': 'iPhone 17', 'environment': 'iOS Simulator',
                'os': '26.2', 'width': 1206, 'height': 2622}
    return {'ios': portrait, **({model + '-landscape': landscape_device(model)
                                 for model in PROFILES} if LANDSCAPE else {})}


def compact_provenance(data):
    if not isinstance(data, dict) or set(data) != {'mode', 'captures'} or data['mode'] != COMPACT_MODE:
        return False
    captured = data['captures']
    return isinstance(captured, dict) and set(captured) == set(COMPACT_SCENES) and all(
        isinstance(row, dict) and set(row) == {'scene', 'sha256'}
        and row['scene'] == COMPACT_SCENES[model] and isinstance(row['sha256'], str)
        and re.fullmatch(r'[0-9a-f]{64}', row['sha256']) for model, row in captured.items()
    )


def complete(root, tag, scenes, commit):
    try:
        manifest = json.loads((root / 'manifest.json').read_text(encoding='utf-8'))
        files = manifest['files']
        expected = media_names(scenes)
        build = json.loads((root / 'build.json').read_text(encoding='utf-8'))
        return (manifest['tag'] == tag and manifest.get('commit') == commit
                and manifest.get('buildSHA256') == digest(root / 'build.json')
                and build['version'] == tag[1:] and build['commit'] == commit
                and build['buildNumber'].isdigit() and datetime.fromisoformat(build['rebuiltAt']).tzinfo is not None
                and manifest.get('channel') == os.environ['CHANNEL']
                and all(manifest.get(k) == v for k, v in recipe_hashes(scenes).items())
                and manifest.get('spec') == SCHEMA and manifest.get('fixture') == FIXTURE
                and manifest.get('devices') == all_devices()
                and (compact_provenance(manifest.get('landscapePoster')) if LANDSCAPE
                     else 'landscapePoster' not in manifest)
                and manifest.get('group') == '0000' and manifest['scenes'] == scenes and set(files) == expected
                and {p.relative_to(root).as_posix() for p in root.rglob('*') if p.is_file()}
                == expected | {'manifest.json', 'build.json', 'README.md'}
                and all(digest(root / name) == files[name] for name in expected)
                and (manifest['channel'] != 'stable' or readme_fan.validate(root, manifest, tag, commit)))
    except (OSError, KeyError, TypeError, ValueError):
        return False


def readme(tag, device):
    size = device['width'], device['height']
    return '\n'.join([f'# Journal {tag} · iOS', '',
             f"{device['model']} · {device['environment']} · iOS {device['os']} · {size[0]} × {size[1]} px.",
             'Группа 0000. Все записи и имена вымышлены.', '',
             '[Версия, номер сборки и дата пересборки](build.json)', '',
             '[Светлая тема](ios/light/) · [Тёмная тема](ios/dark/) · [Рамки PNG](frames/) · [Фирменные макеты](mockups/)', '',
             'raw — исходный кадр. framed-light и framed-dark — белый и чёрный корпуса на прозрачном фоне.',
             'В папке frames пять отдельных рамок iPhone 17: White, Black, Lavender, Sage и Mist Blue.', '',
             '[Персонализация: светлый постер](mockups/personalization.webp) · [Тёмный постер](mockups/personalization-dark.webp)', '',
             '[Первый запуск: светлый постер](mockups/first-run.webp) · [Тёмный постер](mockups/first-run-dark.webp)', '',
             '![Journal — расписание, главная и отметки](mockups/overview.webp)', '',
             *(['## Альбомная ориентация', '',
               'iPhone 17 (2622 × 1206 px) и iPad (A16) (2360 × 1640 px), iOS 26.2 Simulator.', '',
               '![Journal в альбомной ориентации](mockups/landscape.webp)', '',
               '[Рамки iPad (A16): портрет](frames/ipad-a16/portrait/) · '
               '[альбом](frames/ipad-a16/landscape/) · [параметры](frames/ipad-a16/manifest.json)', '']
               if LANDSCAPE else [])])

def validate_publication(root, tag, ids, commit):
    # Never decode images on the write-enabled runner. Check layout before hashing.
    if not isinstance(ids, list) or not all(isinstance(i, str) and re.fullmatch(r'[A-Za-z0-9-]+', i) for i in ids):
        return False
    scenes = names(ids)
    if len(scenes) != SCENE_COUNT or len(set(scenes)) != SCENE_COUNT:
        return False
    if not re.fullmatch(r'[0-9a-f]{40}', commit):
        return False
    if os.environ.get('CHANNEL') not in ('stable', 'beta'):
        return False
    expected = media_names(scenes) | {'manifest.json', 'build.json', 'README.md'}
    dirs = {str(parent) for rel in expected for parent in Path(rel).parents} - {'.'}
    try:
        # lstat rejects links without following them, including the bundle root.
        if not stat.S_ISDIR(root.lstat().st_mode):
            return False
        actual = set()
        for directory, subdirs, files in os.walk(root, followlinks=False):
            folder = Path(directory)
            for name in subdirs:
                child = folder / name
                if child.relative_to(root).as_posix() not in dirs or not stat.S_ISDIR(child.lstat().st_mode):
                    return False
            for name in files:
                child = folder / name
                rel = child.relative_to(root).as_posix()
                info = child.lstat()
                if rel not in expected or not stat.S_ISREG(info.st_mode):
                    return False
                # Reject empty/inordinately large files before reading.
                ceiling = 128 * 1024 if rel in {'manifest.json', 'build.json', 'README.md', readme_fan.PROVENANCE} else 64 * 1024 * 1024
                if not 0 < info.st_size <= ceiling:
                    return False
                actual.add(rel)
        if actual != expected or not complete(root, tag, scenes, commit):
            return False
        manifest = json.loads((root / 'manifest.json').read_text(encoding='utf-8'))
        build = json.loads((root / 'build.json').read_text(encoding='utf-8'))
        return (
            set(manifest) == {'specSHA256', 'fixtureSHA256', 'buildSHA256', 'spec', 'fixture', 'channel',
                              'tag', 'commit', 'group', 'scenes', 'devices', 'files'} | ({'landscapePoster'} if LANDSCAPE else set())
            and set(build) == {'version', 'buildNumber', 'commit', 'rebuiltAt'}
            and (root / 'README.md').read_text(encoding='utf-8') == readme(tag, manifest['devices']['ios'])
        )
    except (OSError, KeyError, TypeError, ValueError):
        return False


def check_legacy(root, tag, commit):
    """Read-only integrity check of a previously published historical gallery."""
    def regular(path, ceiling):
        info = path.lstat()
        return stat.S_ISREG(info.st_mode) and 0 < info.st_size <= ceiling

    metadata = {'manifest.json', 'build.json', 'README.md'}
    try:
        if not stat.S_ISDIR(root.lstat().st_mode):
            return False
        if not all(regular(root / name, 128 * 1024) for name in metadata):
            return False
        manifest = json.loads((root / 'manifest.json').read_text(encoding='utf-8'))
        build = json.loads((root / 'build.json').read_text(encoding='utf-8'))
        files = manifest.get('files')
        if (
            manifest.get('spec') not in ('gallery-v2', 'gallery-v3', 'gallery-v4')
            or manifest.get('channel') != os.environ.get('CHANNEL')
            or manifest.get('tag') != tag or manifest.get('commit') != commit
            or build.get('version') != tag[1:] or build.get('commit') != commit
            or manifest.get('buildSHA256') != digest(root / 'build.json')
            or not isinstance(files, dict) or not 1 <= len(files) <= 1000
        ):
            return False
        if not all(
            (name == readme_fan.PROVENANCE or re.fullmatch(r'(?:ios/(?:light|dark)/[A-Za-z0-9_-]+[.]webp|frames/[A-Za-z0-9_-]+[.]png|mockups/[A-Za-z0-9_-]+[.]webp)', name))
            and isinstance(value, str) and re.fullmatch(r'[0-9a-f]{64}', value)
            for name, value in files.items()
        ):
            return False
        expected = set(files) | metadata
        dirs = {parent.as_posix() for name in files for parent in Path(name).parents} - {'.'}
        seen = set()
        for directory, subdirs, entries in os.walk(root, followlinks=False):
            folder = Path(directory)
            if any(
                (folder / name).relative_to(root).as_posix() not in dirs
                or not stat.S_ISDIR((folder / name).lstat().st_mode)
                for name in subdirs
            ):
                return False
            for name in entries:
                path = folder / name
                rel = path.relative_to(root).as_posix()
                if rel not in expected or not regular(path, 64 * 1024 * 1024):
                    return False
                seen.add(rel)
        fan_files = readme_fan.FILES & set(files)
        return (seen == expected and all(digest(root / name) == value for name, value in files.items())
                and (not fan_files or (manifest['channel'] == 'stable' and fan_files == readme_fan.FILES
                                       and readme_fan.validate(root, manifest, tag, commit))))
    except (OSError, KeyError, TypeError, ValueError):
        return False


def render_scenes(source, output, scenes, size, framed):
    from PIL import Image
    from concurrent.futures import ThreadPoolExecutor


    jobs = []
    for mode in MODES:
        folder = source / mode
        if {p.stem for p in folder.glob('*.png')} != set(scenes):
            raise ValueError(f'Неполная съёмка {mode}')
        dest = output / mode
        dest.mkdir(parents=True)
        jobs.extend((folder, dest, name) for name in scenes)

    def render(job):
        folder, dest, name = job
        with Image.open(folder / (name + '.png')) as png:
            if png.size != size:
                raise ValueError(f'Некорректный размер кадра {folder / name}')
            raw = png.convert('RGB')
        if raw.getbbox() is None:
            raise ValueError(f'Некорректный кадр {folder / name}')
        raw.save(dest / (name + '-raw.webp'), lossless=True, method=2)
        for finish in MODES:
            framed(raw, finish).save(dest / f'{name}-framed-{finish}.webp', quality=94, method=3)

    with ThreadPoolExecutor(max_workers=min(4, os.cpu_count() or 1)) as workers:
        list(workers.map(render, jobs))


def make(source, output, app, tag, commit):
    from frame_finishes import color_frames
    from PIL import Image

    from mockups import frame_layers, framed, posters

    ids = json.loads((app / 'assets/icons/icons.json').read_text(encoding='utf-8'))
    scenes = names(ids)
    device = json.loads((source / 'device.json').read_text(encoding='utf-8'))
    if len(scenes) != SCENE_COUNT or len(set(scenes)) != SCENE_COUNT:
        raise ValueError(f'{SCHEMA} требует {SCENE_COUNT} различных сцен')
    size = (1206, 2622)
    for finish in MODES:
        frame_layers(finish, *size)
    render_scenes(source, output / 'ios', scenes, size, framed)
    device['width'], device['height'] = size
    color_frames(output / 'frames')
    for finish in FINISHES:
        with Image.open(output / 'frames' / f'iphone-{finish}.png') as frame:
            if frame.mode != 'RGBA' or frame.getpixel((0, 0))[3] or frame.getchannel('A').getextrema() != (0, 255):
                raise ValueError(f'Рамка {finish} должна иметь прозрачные поля')
    logo = source_logo(app)
    posters(output, logo, os.environ['CHANNEL'])
    additions = {}
    if LANDSCAPE:
        from landscape import build_compact
        additions['landscapePoster'] = build_compact(source, output, logo, os.environ['CHANNEL'])
    files = {key: digest(output / key) for key in sorted(media_names(scenes, include_fan=False))}
    manifest = {**additions, **recipe_hashes(scenes), 'buildSHA256': record_build(output, tag, commit), 'spec': SCHEMA, 'fixture': FIXTURE, 'channel': os.environ['CHANNEL'], 'tag': tag, 'commit': commit, 'group': '0000', 'scenes': scenes,
                'devices': {**all_devices(), 'ios': device}, 'files': files}
    if manifest['channel'] == 'stable':
        manifest['files'].update(readme_fan.generate(output, manifest, tag, commit))
    (output / 'manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    (output / 'README.md').write_text(readme(tag, device), encoding='utf-8')
    if not complete(output, tag, scenes, commit):
        raise ValueError('Не удалось подтвердить целостность галереи')


if __name__ == '__main__':
    if sys.argv[1] == 'check':
        ids = json.loads(Path(sys.argv[4]).read_text(encoding='utf-8'))
        print('true' if complete(Path(sys.argv[2]), sys.argv[3], names(ids), sys.argv[5]) else 'false')
    elif sys.argv[1] == 'check-legacy':
        print('true' if check_legacy(Path(sys.argv[2]), sys.argv[3], sys.argv[4]) else 'false')
    elif sys.argv[1] == 'verify-publication':
        root, tag, palette, commit = sys.argv[2:6]
        ids = json.loads(Path(palette).read_text(encoding='utf-8'))
        if not validate_publication(Path(root), tag, ids, commit):
            raise SystemExit('Пак галереи не прошёл проверку публикации.')
    else:
        make(*(Path(s) for s in sys.argv[2:5]), *sys.argv[5:7])
