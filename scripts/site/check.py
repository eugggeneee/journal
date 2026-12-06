"""Проверить итоговый Pages-артефакт под префиксом /journal/."""
import argparse
import hashlib
import json
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urlsplit

RAW = 'https://raw.githubusercontent.com/'


class Links(HTMLParser):
    def __init__(self):
        super().__init__()
        self.links = []
        self.ids = set()
        self.lang = None

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == 'html':
            self.lang = attrs.get('lang')
        if 'id' in attrs:
            if attrs['id'] in self.ids:
                raise ValueError(f'Повтор id {attrs["id"]}')
            self.ids.add(attrs['id'])
        for key in ('href','src'):
            if key in attrs:
                self.links.append(attrs[key])


def check(root):
    for file in root.rglob('*.html'):
        parser = Links()
        parser.feed(file.read_text(encoding='utf-8'))
        for url in parser.links:
            if url.startswith('#') and url[1:] not in parser.ids:
                raise ValueError(f'{file}: {url}')
            parts = urlsplit(url)
            if parts.scheme or parts.netloc or not parts.path:
                continue
            if not parts.path.startswith('/journal/'):
                raise ValueError(f'{file}: {url}')
            dest = root / unquote(parts.path[len('/journal/'):])
            if dest.is_dir():
                dest = dest/'index.html'
            if not dest.is_file():
                raise ValueError(f'{file}: {url}')
    for image in json.loads((root/'media/sources.json').read_bytes()):
        url = image['url']
        if url.startswith('/journal/'):
            published = (root/url.removeprefix('/journal/')).read_bytes()
            assert hashlib.sha256(published).hexdigest() == image['sha256'], url
        else:
            assert url.startswith(RAW), url
        assert len(image['sha256']) == 64 and len(image['galleryCommit']) == 40
        assert image['source'].startswith('https://raw.githubusercontent.com/')
        assert image['pages'] or url.startswith('/journal/'), f'кадр нигде не используется: {url}'
    stable = root/'ios/stable.json'
    if stable.exists():
        assert stable.read_bytes() == (root/'ios/source.json').read_bytes()
    for channel in ('stable','beta'):
        file = root/'ios'/f'{channel}.json'
        if file.exists():
            data = json.loads(file.read_bytes())
            assert data['sourceURL'].endswith('/ios/'+file.name)
            assert data['apps'][0]['versions'][0]['downloadURL'].endswith('.ipa')
    for name in ('', 'install', 'releases', 'help'):
        parser = Links()
        parser.feed((root/name/'index.html').read_text(encoding='utf-8'))
        assert parser.lang == 'ru', name
    assert (root/'404.html').is_file()
    html_files = list(root.rglob('*.html'))
    assert len(html_files) == 5, f'ожидались 4 основных страницы и 404, найдено {len(html_files)}'
    assert not any((root / old / 'index.html').exists() for old in ('ru', 'bel', 'en', 'ios', 'android', 'feedback', 'privacy', 'gallery')), 'legacy HTML не должен собираться'
    assert not list(root.glob('assets/fonts/spectral*')), 'шрифт Spectral больше не используется'
    print(f'{len(list(root.rglob("*.html")))} HTML')


if __name__ == '__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('root',type=Path)
    check(parser.parse_args().root)
