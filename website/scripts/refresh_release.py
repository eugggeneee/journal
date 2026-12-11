#!/usr/bin/env python3
"""Refresh the static Journal/AltStore data from the latest public stable release."""
import hashlib
import json
import plistlib
import re
import sys
import tempfile
from pathlib import Path
from urllib.request import Request, urlopen
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / 'dist'
REPO = 'eugggeneee/journal'
PUBLIC = 'https://eugggeneee.github.io/journal/'
RELEASE = f'https://github.com/{REPO}/releases'
BUNDLE = 'eugggeneee.journal'

def remote(url, limit):
    with urlopen(Request(url, headers={'User-Agent':'Journal Stable Website'}), timeout=55) as response:
        payload = response.read(limit + 1)
    if len(payload) > limit:
        raise ValueError(f'Ответ превышает лимит: {url}')
    return payload

def safe_asset(release, name):
    expected = f"{RELEASE}/download/{release['tag_name']}/{name}"
    matches = [a for a in release['assets'] if a['name'] == name and a['state'] == 'uploaded']
    if len(matches) != 1 or matches[0]['browser_download_url'] != expected:
        raise ValueError(f'В релизе отсутствует ожидаемый файл: {name}')
    return matches[0]

def refresh(release, ipa_raw, checksums):
    if (release['draft'] or release['prerelease'] or not release.get('published_at') or
        not re.fullmatch(r'v\d+\.\d+\.\d+(?:\.a[1-9]\d*)?', release['tag_name'])):
        raise ValueError('Ожидался опубликованный стабильный релиз')
    tag = release['tag_name']
    names = {p:f'Journal-{tag}-{p}.{ext}' for p,ext in [('android','apk'),('ios','ipa')]}
    apk = safe_asset(release, names['android'])
    ipa = safe_asset(release, names['ios'])
    sums = {}
    for line in checksums.decode('utf-8').splitlines():
        digest, name = line.split(maxsplit=1)
        sums[Path(name.lstrip('*')).name] = digest
    digest = hashlib.sha256(ipa_raw).hexdigest()
    if (len(ipa_raw) != ipa['size'] or digest != sums.get(ipa['name']) or
        (ipa.get('digest') and ipa['digest'] != 'sha256:' + digest)):
        raise ValueError('Контрольная сумма IPA не совпадает')
    from io import BytesIO
    with ZipFile(BytesIO(ipa_raw)) as file:
        candidates = [p for p in file.namelist() if re.fullmatch(r'Payload/[^/]+\.app/Info\.plist', p)]
        if len(candidates) != 1 or file.getinfo(candidates[0]).file_size > 256_000:
            raise ValueError('Не найдены однозначные метаданные IPA')
        info = plistlib.loads(file.read(candidates[0]))
    version = info['CFBundleShortVersionString']
    build = str(info['CFBundleVersion'])
    if (info['CFBundleIdentifier'] != BUNDLE or
        not re.fullmatch(r'\d+\.\d+\.\d+', version) or
        not re.fullmatch(r'\d+(?:\.\d+)*', build)):
        raise ValueError('Неожиданные Bundle ID, version или buildVersion')
    entry = {
        'version': version,
        'buildVersion': build,
        'date': release['published_at'],
        'localizedDescription':'Стабильный выпуск Journal.',
        'downloadURL': ipa['browser_download_url'],
        'size': ipa['size'],
    }
    if re.fullmatch(r'\d+(?:\.\d+)*',info.get('MinimumOSVersion','')):
        entry['minOSVersion'] = info['MinimumOSVersion']
    feed = {
      'name':'Journal',
      'subtitle':'Стабильные выпуски Journal для iPhone',
      'description':'Неофициальный дневник студента МГТЭК.',
      'iconURL':PUBLIC+'assets/logo.png',
      'website':PUBLIC,
      'tintColor':'4F5B92',
      'apps':[{
        'name':'Journal','bundleIdentifier':BUNDLE,'developerName':'eugggeneee',
        'subtitle':'Расписание и личный журнал МГТЭК',
        'localizedDescription':'Расписание, отметки, пропуски и задания.',
        'iconURL':PUBLIC+'assets/logo.png','tintColor':'4F5B92',
        'category':'education','appPermissions':{'entitlements':[],'privacy':{}},
        'versions':[entry],
      }],
      'news':[],
    }
    return feed, {'tag':tag,'releaseUrl':f'{RELEASE}/tag/{tag}','android':apk['browser_download_url'],'ios':ipa['browser_download_url']}

def update_file(path, payload):
    tmp = path.with_suffix(path.suffix + '.tmp')
    tmp.write_text(json.dumps(payload,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    tmp.replace(path)

def main():
    if len(sys.argv) == 4:
        release = json.loads(Path(sys.argv[1]).read_bytes())
        ipa = Path(sys.argv[2]).read_bytes()
        checksums = Path(sys.argv[3]).read_bytes()
    elif len(sys.argv) == 1:
        release = json.loads(remote(f'https://api.github.com/repos/{REPO}/releases/latest',2_000_000))
        if release.get('draft') or release.get('prerelease'):
            raise ValueError('Стабильный релиз не найден')
        tag = release['tag_name']
        if not re.fullmatch(r'v\d+\.\d+\.\d+(?:\.a[1-9]\d*)?',tag):
            raise ValueError('Неожиданный стабильный тег')
        ipa = remote(safe_asset(release,f'Journal-{tag}-ios.ipa')['browser_download_url'],250_000_000)
        checksums = remote(safe_asset(release,'SHA256SUMS.txt')['browser_download_url'],65_536)
    else:
        raise SystemExit('Использование: refresh_release.py [release.json stable.ipa SHA256SUMS.txt]')
    feed, snapshot = refresh(release,ipa,checksums)
    update_file(DIST/'altstore.json',feed)
    update_file(DIST/'release.json',snapshot)
    print(f"{snapshot['tag']}: {feed['apps'][0]['versions'][0]['version']} (build {feed['apps'][0]['versions'][0]['buildVersion']})")

if __name__ == '__main__':
    main()
