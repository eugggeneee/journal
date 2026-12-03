"""Проверить итоговый Pages-артефакт под префиксом /journal/."""
import argparse
import json
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urlsplit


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
        assert (root/image['url'].removeprefix('/journal/')).is_file(), image['url']
        assert len(image['sha256']) == 64 and len(image['galleryCommit']) == 40
        assert image['source'].startswith('https://raw.githubusercontent.com/')
    stable = root/'ios/stable.json'
    if stable.exists():
        assert stable.read_bytes() == (root/'ios/source.json').read_bytes()
    for channel in ('stable','beta'):
        file = root/'ios'/f'{channel}.json'
        if file.exists():
            data = json.loads(file.read_bytes())
            assert data['sourceURL'].endswith('/ios/'+file.name)
            assert data['apps'][0]['versions'][0]['downloadURL'].endswith('.ipa')
    for slug,code in [('ru','ru'),('bel','be'),('en','en')]:
        for name in ('','ios','android','releases','feedback','gallery','help'):
            parser = Links()
            parser.feed((root/slug/name/'index.html').read_text(encoding='utf-8'))
            assert parser.lang == code
    print(f'{len(list(root.rglob("*.html")))} HTML')


if __name__ == '__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('root',type=Path)
    check(parser.parse_args().root)
