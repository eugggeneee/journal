"""Add validated gallery assets, never clobber app binaries. Index is published last."""
import hashlib
import json
import os
import re
import stat
import subprocess
import sys
import time
import zipfile
from pathlib import Path


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def document(path):
    return json.loads(path.read_text(encoding='utf-8'))


def validate_ids(ids):
    if (not isinstance(ids, list) or not ids or len(ids) != len(set(ids)) or len(ids) > 40
            or not all(isinstance(x, str) and re.fullmatch(r'[A-Za-z0-9-]+', x) for x in ids)):
        raise ValueError('Некорректные палитры точного тега')


def channel(tag):
    return 'beta' if '-beta.' in tag else 'stable'


def validate_release(release, tag):
    if (not re.fullmatch(r'v\d+\.\d+\.\d+(?:\.a\d+|-beta\.\d+)?', tag)
            or release['tag_name'] != tag or release['draft']
            or release['prerelease'] != (channel(tag) == 'beta')):
        raise ValueError('Точный тег не является подходящим опубликованным релизом')


def verify_remote_tag(repo, tag, sha):
    ref = f'refs/tags/{tag}'
    rows = run('git','ls-remote','--exit-code','https://github.com/'+repo,ref,ref+'^{}')
    items = {name: commit for commit, name in (line.split() for line in rows.splitlines())}
    if not re.fullmatch(r'[a-f0-9]{40}', sha) or items.get(ref+'^{}', items.get(ref)) != sha:
        raise ValueError('SHA удалённого тега изменился')


def assets(release):
    return {entry['name']: entry for entry in release['assets']}


def zip_name(tag, palette):
    return f'Journal-{tag}-{palette}-screenshots-v1.zip'


def frames_name(tag):
    return f'Journal-{tag}-device-frames-v1.zip'


def index_name(tag):
    return f'Journal-{tag}-palettes-v1.json'


def asset_details(asset):
    digest = asset.get('digest') or ''
    size = asset['size']
    if (not 0 < size < 2 * 1024**3 or not re.fullmatch(r'sha256:[a-f0-9]{64}', digest)
            or asset['state'] != 'uploaded'):
        raise ValueError(f'Некорректные метаданные release asset: {asset["name"]}')
    return size, digest.split(':',1)[1]


def plan(release, ids):
    validate_ids(ids)
    tag = os.environ['REQUESTED_TAG']
    validate_release(release, tag)
    existing = assets(release)
    ready = index_name(tag) in existing
    if ready:
        for name in [index_name(tag), frames_name(tag), *(zip_name(tag,p) for p in ids)]:
            asset_details(existing[name])
    elif release.get('immutable') is not False:
        raise ValueError('Неизменяемый релиз: текущий рецепт не может безопасно приложить галерею')
    missing = [p for p in ids if zip_name(tag,p) not in existing]
    shards = [{'shard':i//4, 'palettes':','.join(missing[i:i+4])}
              for i in range(0,len(missing),4)] or [{'shard':0,'palettes':''}]
    need_frames = frames_name(tag) not in existing
    for row in shards:
        row['frames'] = need_frames and row['shard'] == 0
    if os.getenv('RECOVER_STABLE') == 'true':
        exact = os.environ['SOURCE_SHA'] == '007c3efcec2b79f11f93aa5964d01253cf65dcfd'
        if tag != 'v1.1.0' or not exact or os.environ['LANDSCAPE'] != 'false':
            raise ValueError('Этот режим восстановления применяется только к исходному v1.1.0')
        expected_last = ['orange', 'deepOrange', 'brown', 'blueGrey']
        if len(ids) != 20 or list(ids)[16:] != expected_last:
            raise ValueError('Исходный порядок тем v1.1.0 изменён')
        shards = [{'shard':4,'palettes':','.join(p for p in expected_last if p in missing),
                   'frames':False}]
    return {'tag':tag,'sha':os.environ['SOURCE_SHA'],'channel':channel(tag),
            'landscape':os.environ['LANDSCAPE'],'ready':str(ready).lower(),
            'has_archives':str(bool(missing) or need_frames).lower(),
            'matrix':json.dumps({'include':shards}, separators=(',',':'))}


def checksum(path):
    with path.open('rb') as file:
        return hashlib.file_digest(file,'sha256').hexdigest()


def publish(root, ids):
    validate_ids(ids)
    repo, tag, sha = (os.environ[key] for key in ('GITHUB_REPOSITORY', 'TAG', 'SOURCE_SHA'))
    wide = os.environ['LANDSCAPE'] == 'true'
    get = lambda: json.loads(run('gh','api',f'repos/{repo}/releases/tags/{tag}'))
    verify_remote_tag(repo, tag, sha)
    release = get()
    validate_release(release, tag)
    existing = assets(release)
    if release.get('immutable') is not False:
        raise ValueError('Релиз стал неизменяемым до загрузки')
    files = {path.name: path for path in root.iterdir()}
    expect = {name for p in ids for name in [zip_name(tag,p), f'{p}.json']}
    expect |= {frames_name(tag), 'frames.json'}
    if not set(files) <= expect or any(not stat.S_ISREG(p.lstat().st_mode) for p in files.values()):
        raise ValueError('Непредусмотренный файл во входном артефакте')
    entries, pending = [], []
    counts = {'raw':112 if wide else 92,'framed':112 if wide else 92,'mockups':16 if wide else 14}

    def entry(name, report, fields, limit):
        if name in existing:
            size, digest = asset_details(existing[name])
        else:
            local, report_path = files[name], files[report]
            size = local.stat().st_size
            if (not 0 < size < limit or report_path.stat().st_size > 8192):
                raise ValueError(f'Некорректный архив: {name}')
            digest = checksum(local)
            if document(report_path) != {'file':name,'bytes':size,'sha256':digest,**fields}:
                raise ValueError(f'Неверные контрольные суммы или состав: {name}')
            if 'palette' in fields:
                with zipfile.ZipFile(local) as zipped:
                    meta = zipped.getinfo('manifest.json')
                    if meta.file_size > 1024**2:
                        raise ValueError(f'Некорректный манифест: {name}')
                    native = json.loads(zipped.read(meta))
                expected_native = {'schema':'journal-gallery-palette/v1','palette':fields['palette'],
                                   'tag':tag,'commit':sha,'channel':channel(tag)}
                if any(native.get(key) != value for key, value in expected_native.items()):
                    raise ValueError(f'Архив не относится к точному релизу: {name}')
            pending.append(str(local))
        return {'file':name,'bytes':size,'sha256':digest,**fields,
                'url':f'https://github.com/{repo}/releases/download/{tag}/{name}'}

    for palette in ids:
        entries.append(entry(zip_name(tag,palette), f'{palette}.json',
                             {'palette':palette,'counts':counts}, 2*1024**3))
    frames = entry(frames_name(tag), 'frames.json', {'count':14 if wide else 5}, 64*1024**2)
    started = time.monotonic()
    if pending:
        subprocess.run(['gh','release','upload',tag,'--repo',repo,*pending], check=True)
    verify_remote_tag(repo, tag, sha)
    after = assets(get())
    for item in [*entries, frames]:
        if asset_details(after[item['file']]) != (item['bytes'],item['sha256']):
            raise ValueError(f'GitHub не подтвердил файл {item["file"]}')
    # Consumers never see an index that purports to represent an incomplete gallery.
    index = root / index_name(tag)
    index.write_text(json.dumps({'schema':'journal-gallery-palettes/v1','tag':tag,'commit':sha,
                                 'channel':channel(tag),'palettes':entries,'frames':frames},
                                ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    subprocess.run(['gh','release','upload',tag,'--repo',repo,str(index)], check=True)
    if asset_details(assets(get())[index.name]) != (index.stat().st_size, checksum(index)):
        raise ValueError('GitHub не подтвердил финальный индекс')
    print(f'Published {len(entries)} palette assets; upload and verification: {time.monotonic()-started:.1f}s')


if __name__ == '__main__':
    command, path, palette_json = sys.argv[1:4]
    ids = document(Path(palette_json))
    if command == 'plan':
        for name, value in plan(document(Path(path)), ids).items():
            print(f'{name}={value}')
    else:
        publish(Path(path), ids)
