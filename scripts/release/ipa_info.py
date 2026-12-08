"""Проверка IPA по метаданным опубликованного релиза."""

import hashlib
import plistlib
import re
import zipfile
from pathlib import Path

BUNDLE_ID = 'eugggeneee.journal'


def verified_info(release: dict, ipa: Path) -> tuple[dict, dict]:
    tag = release['tag_name']
    name = f'Journal-{tag}-ios.ipa'
    asset = next(a for a in release['assets'] if a['name'] == name)
    if ipa.stat().st_size != asset['size'] or 'sha256:' + hashlib.sha256(ipa.read_bytes()).hexdigest() != asset['digest']:
        raise ValueError('IPA отличается от файла релиза')
    with zipfile.ZipFile(ipa) as archive:
        info = plistlib.loads(archive.read('Payload/Runner.app/Info.plist'))
    # iOS marketing version остаётся числовым; публичная .aN-ревизия живёт в
    # metadata релиза и не ломает CFBundleShortVersionString.
    numeric_tag = re.sub(r'\.a\d+(?=-|$)', '', tag[1:]).split('-')[0]
    if info['CFBundleIdentifier'] != BUNDLE_ID or info['CFBundleShortVersionString'] != numeric_tag:
        raise ValueError('Идентификатор приложения или версия IPA не совпадают с релизом')

    return asset, info
