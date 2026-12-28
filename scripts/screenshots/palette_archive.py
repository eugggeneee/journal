"""Assemble a checked, reproducible ZIP per native Journal palette."""
import argparse
import hashlib
import json
import os
import re
import tempfile
import time
import zipfile
from concurrent.futures import ThreadPoolExecutor
from itertools import islice
from pathlib import Path

from PIL import Image

from frame_finishes import shell
from gallery_spec import MODES, POSTERS, poster_path
from landscape import framed as wide_frame, ipad_layers, iphone_layers, poster
from landscape_spec import PROFILES, SCENES as LANDSCAPE_SCENES, device
from mockups import frame_layers, framed, posters
from pack import names
from source_brand import source_logo

IPHONE = ('black','white','mist-blue','sage','lavender')
IPAD = ('silver','blue','pink','yellow')
MATCH = {
    'iphone': {
        'mist-blue': ('blue','lightBlue','cyan','blueGrey'),
        'sage': ('green','lightGreen','lime','teal'),
        'lavender': ('purple','deepPurple','indigo','pink'),
    },
    'ipad': {
        'blue': ('blue','lightBlue','cyan','blueGrey','indigo','teal'),
        'pink': ('pink','red','purple','deepPurple'),
        'yellow': ('yellow','amber','orange','deepOrange','lime'),
    },
}
ENCODE_NAMES = {'white':'light','black':'dark','silver':'light','blue':'dark'}


def finish_for(model, palette, mode):
    fallback = ('white' if mode == 'light' else 'black') if model == 'iphone' else 'silver'
    return next((hardware for hardware, ids in MATCH[model].items() if palette in ids), fallback)


def checksum(path):
    with path.open('rb') as file:
        return hashlib.file_digest(file, 'sha256').hexdigest()


def write_json(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True) + '\n', encoding='utf-8')


def source_specs(model, wide):
    return device(model) if wide else dict(model='iPhone 17', width=1206,
        height=2622, environment='iOS Simulator', os='26.2', orientation='portrait')


def render(source, dest, palette, scene_ids, has_landscape, logo, tag, commit, channel):
    groups, tasks = [], []
    for model, orientation in [('iphone','portrait'), *(
            [(model, 'landscape') for model in PROFILES] if has_landscape else [])]:
        wide = orientation == 'landscape'
        capture = source / 'landscape' / model if wide else source
        capture_info = json.loads((capture / 'device.json').read_text(encoding='utf-8'))
        specs = source_specs(model, wide)
        expected = specs if wide else {k: v for k,v in specs.items() if k not in ('width','height','orientation')}
        if capture_info != expected:
            raise ValueError(f'Native model mismatch for {palette}/{model}/{orientation}')
        scene_set = LANDSCAPE_SCENES if wide else scene_ids
        for mode in MODES:
            physical = finish_for(model, palette, mode)
            finish = ENCODE_NAMES.get(physical, physical)
            if wide:
                (ipad_layers if model == 'ipad' else iphone_layers)(finish)
            else:
                frame_layers(finish, specs['width'], specs['height'])
            folder = f'ios-landscape/{model}/{mode}' if wide else f'ios/{mode}'
            (dest / folder).mkdir(parents=True)
            shots = capture / mode
            if {p.stem for p in shots.glob('*.png')} != set(scene_set):
                raise ValueError(f'Incomplete native capture {palette}/{model}/{orientation}/{mode}')
            index = []
            for scene in sorted(scene_set):
                raw = f'{folder}/{scene}-raw.webp'
                outline = f'{folder}/{scene}-framed.webp' if wide else f'{folder}/{scene}-framed-{mode}.webp'
                tasks.append((shots / f'{scene}.png', dest / raw, dest / outline, model, wide, specs, finish))
                index.append({'id': 'home' if scene == 'home-default' else scene, 'raw': raw, 'framed': outline})
            groups.append({
                'device':model, 'orientation':orientation, 'theme':mode, 'source':specs,
                'finish':physical, 'scenes':index,
                'mockups': ({'landscape': f'mockups/landscape-{mode}.webp'} if wide else
                            {name: poster_path(name, mode) for name in POSTERS}),
            })

    def convert(item):
        path, raw_path, framed_path, model, wide, specs, finish = item
        with Image.open(path) as png:
            raw = png.convert('RGB')
        if raw.size != (specs['width'], specs['height']) or raw.getbbox() is None:
            raise ValueError(f'Incorrect native frame {path}')
        raw.save(raw_path, lossless=True, method=2)
        result = wide_frame(raw, model, finish) if wide else framed(raw, finish)
        result.save(framed_path, quality=94, method=3)

    queue = iter(tasks)
    with ThreadPoolExecutor(max_workers=4) as worker:
        while batch := list(islice(queue, 4)):
            list(worker.map(convert, batch))
    posters(dest, logo, channel, palette=palette, single_palette=True)
    if has_landscape:
        for mode in MODES:
            poster(dest, logo, mode, channel, palette)
    assets = sorted(p.relative_to(dest).as_posix() for p in dest.rglob('*.webp'))
    expected = {p for group in groups for p in [
        *group['mockups'].values(), *(path for s in group['scenes'] for path in (s['raw'],s['framed']))
    ]}
    if set(assets) != expected:
        raise ValueError('Unexpected palette gallery output')
    metadata = {'schema':'journal-gallery-palette/v1','palette':palette,'tag':tag,'commit':commit,
                'channel':channel,'groups':groups,'files':{path:checksum(dest/path) for path in assets}}
    write_json(dest / 'manifest.json', metadata)
    return {'raw': len(tasks), 'framed': len(tasks), 'mockups':len(assets) - 2*len(tasks)}


def add(archive, file, name):
    info = zipfile.ZipInfo(name, date_time=(2026,1,1,0,0,0))
    archive.writestr(info, file.read_bytes())


def pack_palette(source, output, app, palette, tag, commit, channel, has_landscape):
    start = time.monotonic()
    available = json.loads((app / 'assets/icons/icons.json').read_text(encoding='utf-8'))
    if palette not in available or not re.fullmatch(r'[A-Za-z0-9-]+', palette):
        raise ValueError('Unknown palette')
    scenes = set(names(available)) - {f'home-{key}' for key in available if key != 'default'}
    filename = f'Journal-{tag}-{palette}-screenshots-v1.zip'
    path = output / filename
    with tempfile.TemporaryDirectory() as temp:
        dest = Path(temp)
        result = render(source / palette, dest, palette, scenes, has_landscape,
                        source_logo(app), tag, commit, channel)
        rendered = time.monotonic()
        # WebP is already compressed; ZipInfo has deterministic metadata.
        with zipfile.ZipFile(path, 'w') as archive:
            for file in sorted(p for p in dest.rglob('*') if p.is_file()):
                add(archive, file, file.relative_to(dest).as_posix())
    size = path.stat().st_size
    if not 0 < size < 2 * 1024**3:
        raise ValueError(f'Release asset {filename} exceeds limits')
    write_json(output / f'{palette}.json', {'palette':palette,'file':filename,
               'bytes':size,'sha256':checksum(path),'counts':result})
    print(f'{palette}: render {rendered-start:.1f}s; ZIP and hash {time.monotonic()-rendered:.1f}s; '
          f'{size//1024**2} MiB ({result})', flush=True)


def pack_frames(output, tag, wide):
    body = [('iphone','portrait',finish) for finish in IPHONE]
    if wide:
        body += [('iphone','landscape',finish) for finish in IPHONE]
        body += [('ipad','landscape',finish) for finish in IPAD]
    path = output / f'Journal-{tag}-device-frames-v1.zip'
    with tempfile.TemporaryDirectory() as tmp, zipfile.ZipFile(path, 'w') as archive:
        file = Path(tmp) / 'frame.png'
        for model, orientation, name in body:
            finish = ENCODE_NAMES.get(name, name)
            frame = (shell(finish) if orientation == 'portrait' else
                     (iphone_layers if model == 'iphone' else ipad_layers)(finish)[0])
            frame.save(file, optimize=True)
            add(archive, file, f'{model}/{orientation}/{name}.png')
    write_json(output / 'frames.json', {'file':path.name,'bytes':path.stat().st_size,
              'sha256':checksum(path),'count':len(body)})


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    for key in ('source','output','app'):
        p.add_argument(key, type=Path)
    p.add_argument('tag')
    p.add_argument('commit')
    p.add_argument('channel', choices=('stable','beta'))
    p.add_argument('palettes')
    p.add_argument('--landscape', action='store_true')
    p.add_argument('--standalone-frames', action='store_true')
    a = p.parse_args()
    a.output.mkdir(parents=True, exist_ok=True)
    os.environ['JOURNAL_ARTWORK_PALETTES'] = str(a.app.resolve() / 'scripts/icons/artwork_palettes.json')
    if a.standalone_frames:
        pack_frames(a.output, a.tag, a.landscape)
    for palette in filter(None, a.palettes.split(',')):
        pack_palette(a.source,a.output,a.app,palette,a.tag,a.commit,a.channel,a.landscape)
