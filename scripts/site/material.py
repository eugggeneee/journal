"""Подготовка релизов и проверенных кадров для статического сайта."""
import hashlib
import json
import re
import shutil
import subprocess
from pathlib import Path


REPO = 'eugggeneee/journal'
BASE = '/journal/'
ORIGIN = 'https://eugggeneee.github.io'
RAW = f'https://raw.githubusercontent.com/{REPO}/screenshots/pack/'
TAG = re.compile(r'^v(?P<major>\d+)\.(?P<minor>\d+)\.(?P<patch>\d+)(?:\.a(?P<revision>\d+))?(?:-(?P<channel>beta|rc)\.(?P<pre>\d+))?$')


def read_json(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))


def releases(pages):
    result = []
    for page in pages:
        for item in page:
            match = TAG.fullmatch(item['tag_name'])
            channel = match.group('channel') if match else None
            if not match or item['draft'] or bool(channel) != item['prerelease']:
                continue
            tag = item['tag_name']
            body = (item['body'] or '').replace('\r\n', '\n').strip()
            notes = re.search(r'^#{1,4}\s+Что нового\s*$\n(.*?)(?=^#{1,3}\s|\Z)', body, re.M | re.S)
            assets = {a['name']: a for a in item['assets'] if a['state'] == 'uploaded'}
            result.append(dict(tag=tag, channel=channel or 'stable', date=item['published_at'][:10],
                               notes=(notes[1] if notes else body).strip(), assets=assets, raw=item,
                               order=(int(match.group('major')), int(match.group('minor')), int(match.group('patch')),
                                      {None: 2, 'rc': 1, 'beta': 0}[channel],
                                      int(match.group('pre') or 0), int(match.group('revision') or 0))))
    return sorted(result, key=lambda item: item['order'], reverse=True)


class Gallery:
    def __init__(self, checkout, channel, output):
        self.root = checkout / 'pack' / channel
        self.manifest = read_json(self.root / 'manifest.json')
        self.build = read_json(self.root / 'build.json')
        self.channel = channel
        self.tag = self.manifest['tag']
        self.commit = self.manifest['commit']
        if (self.manifest['channel'] != channel or self.build['commit'] != self.commit
                or self.build['version'] != self.tag[1:]):
            raise ValueError(f'Несогласованные метаданные {channel}')
        tag_commit = subprocess.check_output(['git', 'rev-parse', f'{self.tag}^{{commit}}'], text=True).strip()
        if tag_commit != self.commit:
            raise ValueError(f'Коммит тега {self.tag} отличается от галереи')
        self.output = output
        self.ref = subprocess.check_output(['git', '-C', str(checkout), 'rev-parse', 'HEAD'], text=True).strip()
        self.registry = {}

    def image(self, name, width=0):
        if (name, width) in self.registry:
            return self.registry[name, width]['url']
        digest = self.manifest['files'][name]
        src = self.root / name
        if hashlib.sha256(src.read_bytes()).hexdigest() != digest:
            raise ValueError(f'Неверная сумма {src}')
        dest = Path('media') / self.channel / f'{src.stem}-{digest[:16]}-{width}{src.suffix}'
        path = self.output / dest
        path.parent.mkdir(parents=True, exist_ok=True)
        if width:
            from PIL import Image
            with Image.open(src) as im:
                im.thumbnail((width, 2**14), Image.Resampling.LANCZOS)
                im.save(path, quality=85, method=4)
        else:
            shutil.copyfile(src, path)
        url = BASE + dest.as_posix()
        self.registry[name, width] = dict(url=url, channel=self.channel, tag=self.tag, commit=self.commit,
                                          galleryCommit=self.ref, path=name, sha256=digest,
                                          source=f'https://raw.githubusercontent.com/{REPO}/screenshots/pack/{self.channel}/{name}')
        return url

    def url(self, name):
        """Абсолютный адрес кадра в ветке screenshots: замена файла в репозитории обновляет сайт без пересборки."""
        if (name, 'raw') in self.registry:
            return self.registry[name, 'raw']['url']
        if name not in self.manifest['files']:
            raise KeyError(f'Нет кадра {name} в манифесте {self.channel}')
        url = f'{RAW}{self.channel}/{name}'
        self.registry[name, 'raw'] = dict(url=url, channel=self.channel, tag=self.tag, commit=self.commit,
                                          galleryCommit=self.ref, path=name, sha256=self.manifest['files'][name], source=url)
        return url

    def has(self, name):
        return name in self.manifest['files']

    def shot(self, scene, mode='light'):
        """Кадр сцены в рамке iPhone, абсолютный адрес."""
        return self.url(f'ios/{mode}/{scene}-framed-{mode}.webp')

    def pattern(self, scene_prefix='home-'):
        """Шаблон адреса для подмены кадров главной по палитре в браузере."""
        return f'{RAW}{self.channel}/ios/{{mode}}/{scene_prefix}{{id}}-framed-{{mode}}.webp'

    def screen(self, scene, mode='light', width=420, framed=True):
        finish = f'framed-{mode}' if framed else 'raw'
        return self.image(f'ios/{mode}/{scene}-{finish}.webp', width)
