"""Generate compact website derivatives from the exact published stable gallery."""
from concurrent.futures import ThreadPoolExecutor
from hashlib import file_digest, sha256
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.request import Request, urlopen
import argparse
import io
import json
import re
import shutil
import zipfile

from PIL import Image, ImageOps

REPO = 'eugggeneee/journal'
API = f'https://api.github.com/repos/{REPO}'
WEB = f'https://github.com/{REPO}/releases/download'
SCHEMA = 'journal-site-gallery/v1'
MODES = ('light', 'dark')
SCREENS = {'home-default': 'home', 'schedule': 'schedule', 'grades': 'grades'}
# Normalized crops preserve the app's large display typography inside each glyph.
CROPS = (
    ('home', (.04, .08, .83, .47)),
    ('schedule', (.02, .09, .83, .40)),
    ('grades', (.05, .13, .89, .47)),
    ('home', (.04, .31, .87, .65)),
    ('grades', (.11, .26, .96, .65)),
    ('absences', (.06, .16, .90, .56)),
    ('schedule', (.10, .29, .96, .63)),
)
HEX = re.compile(r'[0-9A-F]{6}')
SHA = re.compile(r'[0-9a-f]{64}')
TAG = re.compile(r'v\d+\.\d+\.\d+(?:\.a[1-9]\d*)?')
ID = re.compile(r'[A-Za-z0-9-]+')
PNG_LIMIT = 12 * 1024**2
ZIP_LIMIT = 512 * 1024**2


def fail(ok, why):
    if not ok:
        raise ValueError(why)


def open_url(url):
    return urlopen(Request(url, headers={'User-Agent':'Journal-Pages-Gallery/1'}), timeout=70)


def read_json(url):
    with open_url(url) as stream:
        return json.loads(stream.read(4 * 1024**2))


def file_data(archive, manifest, name):
    fail(re.fullmatch(r'ios/(?:light|dark)/[\w-]+\.webp', name, re.ASCII),
         'Invalid portrait media path')
    info = archive.getinfo(name)
    fail(0 < info.file_size < PNG_LIMIT, 'Invalid portrait media size')
    data = archive.read(info)
    fail(sha256(data).hexdigest() == manifest['files'].get(name), 'Portrait media hash mismatch')
    return data


def write_webp(image, path, size, mode, quality):
    image = image.convert(mode)
    image.thumbnail(size, Image.Resampling.LANCZOS)
    image.save(path, 'WEBP', quality=quality, method=5)


def materialize(archive_path, entry, tag, commit, seed, destination):
    base = destination / seed
    base.mkdir()
    with zipfile.ZipFile(archive_path) as z:
        fail(z.getinfo('manifest.json').file_size < 200_000, 'Invalid palette manifest size')
        manifest = json.loads(z.read('manifest.json'))
        fail((manifest.get('schema'), manifest.get('tag'), manifest.get('commit'),
              manifest.get('channel'), manifest.get('palette')) ==
             ('journal-gallery-palette/v1', tag, commit, 'stable', entry['palette']),
             'Palette manifest does not match the stable release')
        results = {}
        for mode in MODES:
            groups = [x for x in manifest['groups']
                      if (x['device'], x['orientation'], x['theme']) == ('iphone','portrait',mode)]
            fail(len(groups) == 1, 'Expected one native iPhone portrait group')
            group = groups[0]
            fail(group['source']['model'] == 'iPhone 17' and
                 (group['source']['width'], group['source']['height']) == (1206,2622),
                 'Unexpected source geometry')
            # The original neutral black shell is two pixels taller.
            finish = group['finish']
            fail(finish in {'black', 'white', 'mist-blue', 'sage', 'lavender'},
                 'Unknown iPhone 17 finish')
            frame_size = (1367,2759 if finish == 'black' else 2757)
            scenes = {x['id']:x for x in group['scenes']}
            fail(len(scenes) == len(group['scenes']) == 46, 'Missing portrait scenes')
            folder = base / mode
            folder.mkdir()
            prefix = f'assets/gallery/{seed}/{mode}'
            screens, glyphs = {}, []
            for key, scene in SCREENS.items():
                filename = f'{key}.webp'
                src = scenes[scene]['framed']
                fail(src.startswith(f'ios/{mode}/'), 'Framed theme mismatch')
                with Image.open(io.BytesIO(file_data(z,manifest,src))) as image:
                    fail(image.size == frame_size, 'Framed portrait geometry mismatch')
                    write_webp(image,folder/filename,(720,1453),'RGBA',86)
                screens[key] = f'{prefix}/{filename}'
            raw = {}
            for i,(scene, box) in enumerate(CROPS,1):
                if scene not in raw:
                    src = scenes[scene]['raw']
                    fail(src.startswith(f'ios/{mode}/'), 'Raw theme mismatch')
                    with Image.open(io.BytesIO(file_data(z,manifest,src))) as image:
                        fail(image.size == (1206,2622), 'Raw portrait geometry mismatch')
                        raw[scene] = image.convert('RGB')
                image = raw[scene]
                coords = tuple(round(v * (image.width if n % 2 == 0 else image.height))
                               for n,v in enumerate(box))
                crop = ImageOps.fit(image.crop(coords), (300,420), Image.Resampling.LANCZOS)
                name = f'wordmark-{i}.webp'
                write_webp(crop,folder/name,(300,420),'RGB',84)
                glyphs.append(f'{prefix}/{name}')
            results[mode] = {'screens':screens,'wordmark':glyphs}
        return seed,results


def download(entry, tmp):
    local = tmp / entry['file']
    with open_url(entry['url']) as stream, local.open('xb') as f:
        remaining = entry['bytes']
        while remaining:
            block = stream.read(min(1024**2, remaining))
            fail(bool(block), 'Palette archive download ended early')
            f.write(block)
            remaining -= len(block)
        fail(not stream.read(1), 'Palette archive exceeds declared size')
    with local.open('rb') as f:
        fail(file_digest(f,'sha256').hexdigest() == entry['sha256'], 'Palette ZIP hash mismatch')
    return local


def refresh(dist, palette_file):
    tag = json.loads((dist/'release.json').read_text())['tag']
    fail(TAG.fullmatch(tag), 'Website needs a stable release')
    release = read_json(f'{API}/releases/tags/{tag}')
    fail(release['tag_name'] == tag and release['draft'] is False
         and release['prerelease'] is False, 'GitHub release is not exact stable')
    index_name = f'Journal-{tag}-palettes-v1.json'
    assets = {x['name']:x for x in release['assets']}
    asset = assets.get(index_name)
    if not asset:
        raise FileNotFoundError(f'Stable palette gallery for {tag} has not been published')
    base = f'{WEB}/{tag}/'
    with open_url(base+index_name) as stream:
        body = stream.read(100_000)
    fail(asset.get('state') == 'uploaded' and asset['size'] == len(body) and
         asset.get('digest') == f'sha256:{sha256(body).hexdigest()}', 'Public gallery index hash mismatch')
    catalog = json.loads(body)
    tag_ref = read_json(f'{API}/git/ref/tags/{tag}')['object']
    if tag_ref['type'] == 'tag':
        tag_ref = read_json(f"{API}/git/tags/{tag_ref['sha']}")['object']
    commit = tag_ref['sha']
    fail(tag_ref['type'] == 'commit' and
         (catalog.get('schema'), catalog.get('tag'), catalog.get('commit'), catalog.get('channel')) ==
         ('journal-gallery-palettes/v1',tag,commit,'stable'), 'Gallery index does not match stable tag')
    palette = json.loads(palette_file.read_text())
    seeds = {row['id']:row['seed'].upper() for row in palette}
    rows = catalog['palettes']
    fail(len(seeds) == len(rows) == len({x['palette'] for x in rows}) == 20
         and set(seeds) == {x['palette'] for x in rows} and len(set(seeds.values())) == 20
         and all(ID.fullmatch(x) and HEX.fullmatch(v) for x,v in seeds.items()), 'Palette IDs do not match')
    for row in rows:
        name = f"Journal-{tag}-{row['palette']}-screenshots-v1.zip"
        exact = assets[name]
        fail(row['file'] == name and row['url'] == base+name and
             isinstance(row['bytes'],int) and 0 < row['bytes'] < ZIP_LIMIT and
             SHA.fullmatch(row['sha256']) and exact['state'] == 'uploaded' and
             exact['size'] == row['bytes'] and exact['digest'] == f"sha256:{row['sha256']}",
             'Invalid public palette asset')
    # Write a complete change only when every palette has passed.
    with TemporaryDirectory(dir=dist) as work:
        tmp = Path(work)
        stage = tmp/'gallery'
        stage.mkdir()
        def produce(entry):
            source = download(entry,tmp)
            try:
                return materialize(source,entry,tag,commit,seeds[entry['palette']],stage)
            finally:
                source.unlink()
        with ThreadPoolExecutor(max_workers=4) as threads:
            results = dict(threads.map(produce,rows))
        manifest = {'schema':SCHEMA,'tag':tag,'commit':commit,'palettes':results}
        (tmp/'gallery.json').write_text(json.dumps(manifest,ensure_ascii=False,separators=(',',':'))+'\n')
        output = dist/'assets'/'gallery'
        if output.is_dir():
            shutil.rmtree(output)
        stage.rename(output)
        (tmp/'gallery.json').replace(dist/'gallery.json')
    print(f'{tag}: 20 palettes, 40 appearances, 400 optimized derivatives')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('dist',type=Path)
    parser.add_argument('palette',type=Path)
    args = parser.parse_args()
    try:
        refresh(args.dist, args.palette)
    except FileNotFoundError as ex:
        # Distinguish a missing catalog (not published yet) from other source/IO errors.
        if not str(ex).startswith('Stable palette gallery for '):
            raise
        print(ex)
        raise SystemExit(78) from None
