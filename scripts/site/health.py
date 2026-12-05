"""Проверить опубликованные страницы, оба канала и их ресурсы с повторной попыткой."""
import json
import time
from urllib.error import HTTPError
from urllib.parse import urljoin
from urllib.request import Request, urlopen

ROOT = 'https://eugggeneee.github.io/journal/'


def fetch(url, method='GET', expected=200):
    for attempt in range(3):
        try:
            with urlopen(Request(url, method=method, headers={'User-Agent':'Journal-Pages-Check'}), timeout=25) as response:
                if response.status != expected:
                    raise ValueError(f'{url}: HTTP {response.status}, expected {expected}')
                return response.read()
        except HTTPError as error:
            if error.code == expected:
                return error.read()
            if attempt == 2:
                raise
        except OSError:
            if attempt == 2:
                raise
        time.sleep(3*(attempt+1))


def check():
    for route in ('', 'install/', 'releases/', 'gallery/', 'help/'):
        assert b'Journal' in fetch(ROOT+route), route
    for route in ('ru/', 'bel/', 'en/', 'ios/', 'android/', 'feedback/', 'privacy/'):
        fetch(ROOT+route, expected=404)
    assert b'4:04' in fetch(ROOT+'health-missing-page/', expected=404)
    snapshot = json.loads(fetch(ROOT+'build.json'))
    for channel, release in snapshot['channels'].items():
        html = fetch(ROOT+'install/')
        assert release['tag'].encode() in html
        for platform in ('ios', 'android'):
            asset = release['assets'].get(platform)
            if asset:
                assert asset.encode() in html
                fetch(asset, 'HEAD')
        if not release['assets'].get('ios'):
            continue
        source = json.loads(fetch(ROOT+'ios/'+channel+'.json'))
        card = source['apps'][0]
        version = card['versions'][0]
        assert version['marketingVersion'] == release['tag'][1:]
        assert version['downloadURL'] == release['assets']['ios']
        for url in [card['iconURL'],*card.get('screenshotURLs',[]),source.get('headerURL')]:
            if url:
                fetch(url,'HEAD')
        if channel == 'stable':
            assert source == json.loads(fetch(ROOT+'ios/source.json'))
    for entry in json.loads(fetch(ROOT+'media/sources.json'))[:6]:
        fetch(urljoin(ROOT, entry['url']), 'HEAD')
    print(json.dumps(snapshot,ensure_ascii=False))


if __name__ == '__main__':
    check()
