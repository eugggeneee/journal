#!/usr/bin/env python3
"""Build the AltStore source from the current verified stable IPA."""
import hashlib
import json
import plistlib
import re
import sys
from pathlib import Path
from urllib.request import Request, urlopen
from zipfile import ZipFile

REPO = 'eugggeneee/journal'
ICON = f'https://raw.githubusercontent.com/{REPO}/main/docs/altstore-icon.png'
RELEASE = f'https://github.com/{REPO}/releases'
BUNDLE = 'eugggeneee.journal'

def remote(url, limit):
    with urlopen(Request(url, headers={'User-Agent':'Journal AltStore Source'}), timeout=55) as response:
        payload = response.read(limit + 1)
    if not 0 < len(payload) <= limit:
        raise ValueError(f'Ответ превышает лимит: {url}')
    return payload

def safe_asset(release, name):
    expected = f"{RELEASE}/download/{release['tag_name']}/{name}"
    matches = [a for a in release['assets'] if a['name'] == name and a['state'] == 'uploaded']
    if len(matches) != 1 or matches[0]['browser_download_url'] != expected:
        raise ValueError(f'В релизе отсутствует ожидаемый файл: {name}')
    asset = matches[0]
    if not re.fullmatch(r'sha256:[a-f0-9]{64}', str(asset.get('digest'))) or type(asset['size']) is not int or not 0 < asset['size'] <= 250_000_000:
        raise ValueError(f'Некорректный размер или контрольная сумма: {name}')
    return asset

def refresh(release, ipa_raw, checksums):
    if (release['draft'] or release['prerelease'] or not release.get('published_at') or
        not re.fullmatch(r'v\d+\.\d+\.\d+(?:\.a[1-9]\d*)?', release['tag_name'])):
        raise ValueError('Ожидался опубликованный стабильный релиз')
    tag = release['tag_name']
    ipa = safe_asset(release, f'Journal-{tag}-ios.ipa')
    if any(asset['name'] == 'SHA256SUMS.txt' for asset in release['assets']):
        # Historical releases also provided a manifest with an asset digest.
        sums = safe_asset(release, 'SHA256SUMS.txt')
        if (sums['size'] > 65_536 or len(checksums) != sums['size'] or
                sums['digest'] != 'sha256:' + hashlib.sha256(checksums).hexdigest()):
            raise ValueError('Контрольная сумма SHA256SUMS.txt не совпадает')
    else:
        lines = (release.get('body') or '').splitlines()
        checksums = '\n'.join(line for line in lines if re.fullmatch(
            r'[0-9a-f]{64} +\*?' + re.escape(ipa['name']), line.strip())).encode()
    listed = []
    for line in checksums.decode('utf-8').splitlines():
        if line.strip():
            recorded, name = line.split(maxsplit=1)
            if name.lstrip('*') == ipa['name']:
                listed.append(recorded)
    digest = hashlib.sha256(ipa_raw).hexdigest()
    if (len(ipa_raw) != ipa['size'] or listed != [digest] or
            ipa['digest'] != 'sha256:' + digest):
        raise ValueError('Контрольная сумма IPA не совпадает')
    from io import BytesIO
    with ZipFile(BytesIO(ipa_raw)) as file:
        candidates = [p for p in file.namelist() if re.fullmatch(r'Payload/[^/]+\.app/Info\.plist', p)]
        if len(candidates) != 1 or file.getinfo(candidates[0]).file_size > 256_000:
            raise ValueError('Не найдены однозначные метаданные IPA')
        info = plistlib.loads(file.read(candidates[0]))
        extension = candidates[0].removesuffix('Info.plist') + 'PlugIns/JournalWidgets.appex/Info.plist'
        rights = ['com.apple.security.application-groups'] if extension in file.namelist() else []
    version = info['CFBundleShortVersionString']
    build = str(info['CFBundleVersion'])
    if (info['CFBundleIdentifier'] != BUNDLE or
        version != re.sub(r'\.a[1-9]\d*$', '', tag[1:]) or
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
      'iconURL':ICON,
      'tintColor':'4F5B92',
      'apps':[{
        'name':'Journal','bundleIdentifier':BUNDLE,'developerName':'eugggeneee',
        'subtitle':'Расписание и личный журнал МГТЭК',
        'localizedDescription':'Расписание, отметки, пропуски и задания.',
        'iconURL':ICON,'tintColor':'4F5B92',
        'category':'education','appPermissions':{'entitlements':rights,'privacy':{}},
        'versions':[entry],
      }],
      'news':[],
    }
    return feed

def update_file(path, payload):
    tmp = path.with_suffix(path.suffix + '.tmp')
    tmp.write_text(json.dumps(payload,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    tmp.replace(path)

def main():
    if len(sys.argv) not in (2, 5):
        raise SystemExit('Использование: altstore_feed.py КАТАЛОГ [release.json stable.ipa SHA256SUMS.txt]')
    dist = Path(sys.argv[1])
    if len(sys.argv) == 5:
        release = json.loads(Path(sys.argv[2]).read_bytes())
        ipa = Path(sys.argv[3]).read_bytes()
        checksums = Path(sys.argv[4]).read_bytes()
    else:
        release = json.loads(remote(f'https://api.github.com/repos/{REPO}/releases/latest',2_000_000))
        if release.get('draft') or release.get('prerelease'):
            raise ValueError('Стабильный релиз не найден')
        tag = release['tag_name']
        if not re.fullmatch(r'v\d+\.\d+\.\d+(?:\.a[1-9]\d*)?',tag):
            raise ValueError('Неожиданный стабильный тег')
        ipa = remote(safe_asset(release,f'Journal-{tag}-ios.ipa')['browser_download_url'],250_000_000)
        checksums = None
        if any(asset['name'] == 'SHA256SUMS.txt' for asset in release['assets']):
            checksums = remote(safe_asset(release,'SHA256SUMS.txt')['browser_download_url'],65_536)
    feed = refresh(release, ipa, checksums)
    dist.mkdir(parents=True, exist_ok=True)
    target = dist / 'altstore.json'
    if set(dist.iterdir()) - {target} or target.is_symlink() or (target.exists() and not target.is_file()):
        raise ValueError('Каталог источника должен содержать только altstore.json')
    update_file(target, feed)
    version = feed['apps'][0]['versions'][0]
    print(f"{release['tag_name']}: {version['version']} (build {version['buildVersion']})")

if __name__ == '__main__':
    main()
