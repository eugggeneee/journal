"""Получить согласованные входные данные Pages от GitHub."""
import argparse
import hashlib
import re
import json
import subprocess
from pathlib import Path

from material import REPO, releases


def git(*args):
    return subprocess.check_output(['git', *map(str, args)], text=True).strip()


def verify_files(release, cache):
    assets = release['assets']
    files = [a for a in assets.values() if a['name'].endswith(('.ipa','.apk'))]
    if not files:
        return
    listing = assets.get('SHA256SUMS.txt')
    if not listing:
        raise ValueError('Нет SHA256SUMS.txt у '+release['tag'])
    digest = listing['digest'].removeprefix('sha256:')
    if not re.fullmatch('[0-9a-f]{64}', digest):
        raise ValueError('Неверная сумма списка файлов')
    cache.mkdir(exist_ok=True)
    path = cache/digest
    if not path.is_file():
        body = subprocess.check_output(['gh','release','download',release['tag'],'--repo',REPO,
                                        '--pattern','SHA256SUMS.txt','--output','-'])
        path.write_bytes(body)
    body = path.read_bytes()
    if hashlib.sha256(body).hexdigest() != digest or len(body) != listing['size']:
        raise ValueError('Повреждён список сумм '+release['tag'])
    checks = dict((name, sha) for sha,name in re.findall(r'^([0-9a-f]{64})\s+\*?([^\r\n]+)$',body.decode(),re.M))
    for asset in files:
        name = asset['name']
        if checks.get(name) != asset['digest'].removeprefix('sha256:') or asset['size'] <= 0:
            raise ValueError('Не совпадает подпись файла '+name)
        expected = 'https://github.com/'+REPO+'/releases/download/'+release['tag']+'/'+name
        if asset['browser_download_url'] != expected:
            raise ValueError('Неожиданный адрес файла '+name)


def prepare(directory):
    directory.mkdir(parents=True, exist_ok=True)
    pages = subprocess.check_output(['gh','api','--paginate','--slurp',f'repos/{REPO}/releases?per_page=100'])
    items = releases(json.loads(pages))
    for item in items:
        verify_files(item, directory/'checksums')
    checkout = directory/'screens'
    if not checkout.exists():
        git('clone','--quiet','--filter=blob:none','--single-branch','-b','screenshots',f'https://github.com/{REPO}.git',checkout)
    else:
        if git('-C', checkout, 'rev-parse', '--is-shallow-repository') == 'true':
            git('-C', checkout, 'fetch', '--quiet', '--unshallow', 'origin')
        git('-C',checkout,'fetch','--quiet',f'https://github.com/{REPO}.git','refs/heads/screenshots')
        git('-C',checkout,'checkout','--quiet','--detach','FETCH_HEAD')
    for channel in ('stable','beta'):
        release = next((r for r in items if r['channel']==channel),None)
        manifest = checkout/'pack'/channel/'manifest.json'
        if manifest.exists():
            tag = json.loads(manifest.read_bytes())['tag']
            git('fetch','--quiet','origin',f'refs/tags/{tag}:refs/tags/{tag}')
        if not release:
            continue
        tag = release['tag']
        git('fetch','--quiet','origin',f'refs/tags/{tag}:refs/tags/{tag}')
        name = f'Journal-{tag}-ios.ipa'
        if name in release['assets']:
            subprocess.run(['gh','release','download',tag,'--repo',REPO,'--pattern',name,'--dir',str(directory),'--clobber'],check=True)
    (directory/'releases.json').write_bytes(pages)


if __name__ == '__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('directory',type=Path)
    prepare(parser.parse_args().directory)
