"""Render the chosen Journal README fan from hash-verified native gallery inputs."""
from __future__ import annotations

import argparse
import hashlib
import io
import json
from pathlib import Path
import re
import tempfile

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
SIZE = (1440, 820)
MODES = ('light', 'dark')
# Back-to-front: absences/tasks, schedule/grades, and the home hero.
LAYOUT = (
    ('absences', 280, 448, 535, 20, -.30),
    ('tasks', 1160, 448, 535, -20, .30),
    ('schedule', 505, 410, 633, 8, -.25),
    ('grades', 935, 410, 633, -8, .25),
    ('home-default', 720, 370, 700, 0, 0),
)
SCENES = tuple(item[0] for item in LAYOUT)
SHA = re.compile(r'[0-9a-f]{40}')
DIGEST = re.compile(r'[0-9a-f]{64}')
TAG = re.compile(r'v\d+\.\d+\.\d+-beta\.[1-9]\d*')


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def read_json(path):
    def unique(pairs):
        obj = {}
        for key, value in pairs:
            require(key not in obj, f'Duplicate key: {key}')
            obj[key] = value
        return obj
    return json.loads(path.read_bytes(), object_pairs_hook=unique)


def verified_image(path, expected, *, screenshot):
    require(isinstance(expected, str) and DIGEST.fullmatch(expected), f'Missing digest: {path.name}')
    data = path.read_bytes()
    require(digest(data) == expected, f'Unexpected image bytes: {path.name}')
    with Image.open(io.BytesIO(data)) as original:
        original.load()
        require(original.format == 'PNG' and original.mode == 'RGBA', f'Expected native RGBA PNG: {path.name}')
        image = original.copy()
    alpha = image.getchannel('A')
    if screenshot:
        require(image.size == (1206, 2622) and alpha.getextrema() == (255, 255), 'Unexpected native portrait geometry')
    else:
        require(image.size == (782, 1568) and alpha.getextrema() == (0, 255) and alpha.getpixel((0, 0)) == 0,
                'Unexpected iPhone 17 frame geometry')
    return image


def read_inputs(capture_dir, pack_dir, gallery_revision):
    require(SHA.fullmatch(gallery_revision), 'Invalid immutable screenshots revision')
    capture_path = capture_dir / 'capture.json'
    pack_path = pack_dir / 'manifest.json'
    capture, pack = read_json(capture_path), read_json(pack_path)
    tag = capture.get('tag', '')
    source = capture.get('source', '')
    recipe = capture.get('recipe', '')
    release_key = capture.get('releaseKey', '')
    require(isinstance(tag, str) and TAG.fullmatch(tag), 'Expected released beta tag')
    require(all(isinstance(x, str) and SHA.fullmatch(x) for x in (source, recipe)), 'Invalid capture source or recipe')
    require(isinstance(release_key, str) and DIGEST.fullmatch(release_key), 'Invalid release key')
    require(capture.get('schema') == 'journal-app-originals-v1' and capture.get('scope') == 'full' and
            capture.get('profile') == 'portrait', 'Expected complete native portrait capture')
    device = capture.get('device', {})
    require(device.get('environment') == 'iOS Simulator' and device.get('model') == 'iPhone 17',
            'Expected actual iPhone 17 simulator evidence')
    require(pack.get('channel') == 'beta' and pack.get('tag') == tag and pack.get('commit') == source,
            'Frame pack belongs to a different release')
    prefix = f'app-screens/releases/{tag}/{release_key}/ios/portrait'
    inputs, screens, frames = {}, {}, {}
    for mode in MODES:
        folder = f'{mode}'
        frame = f'frames/iphone-{mode}.png'
        value = pack.get('files', {}).get(frame)
        frames[mode] = verified_image(pack_dir / frame, value, screenshot=False)
        inputs[f'pack/beta/{frame}'] = value
        screens[mode] = {}
        for scene in SCENES:
            key = f'{folder}/{scene}.png'
            value = capture.get('files', {}).get(key)
            screens[mode][scene] = verified_image(capture_dir / key, value, screenshot=True)
            inputs[f'{prefix}/{key}'] = value
    proof = {
        'schema': 'journal-readme-fan-v1',
        'tag': tag, 'source': source, 'recipe': recipe, 'releaseKey': release_key,
        'galleryRevision': gallery_revision, 'device': device,
        'nativeCapture': {'path': f'{prefix}/capture.json', 'sha256': digest(capture_path.read_bytes())},
        'framePack': {'path': 'pack/beta/manifest.json', 'sha256': digest(pack_path.read_bytes())},
        'sources': inputs, 'layout': 'whole-journal', 'scenes': list(SCENES),
        'themes': {'light': 'standard-light / white frame', 'dark': 'standard-dark / black frame'},
        'outputSize': list(SIZE),
    }
    return screens, frames, proof


def framed(raw, housing):
    openings = housing.getchannel('A').point(lambda alpha: 255 if alpha < 128 else 0)
    ImageDraw.floodfill(openings, (housing.width // 2, housing.height // 2), 128)
    mask = openings.point(lambda value: 255 if value == 128 else 0)
    left, top, right, bottom = mask.getbbox()
    sx, sy = raw.width / (right - left), raw.height / (bottom - top)
    size = (round(housing.width * sx), round(housing.height * sy))
    display = Image.new('RGBA', size)
    display.paste(raw, (round(left * sx), round(top * sy)))
    display.putalpha(mask.filter(ImageFilter.MaxFilter(5)).resize(size, Image.Resampling.LANCZOS))
    result = Image.alpha_composite(display, housing.resize(size, Image.Resampling.LANCZOS))
    return result.crop(result.getchannel('A').getbbox())


def solve(rows, values):
    """Solve the small projective calibration without adding dependencies."""
    matrix = [list(row) + [value] for row, value in zip(rows, values)]
    count = len(matrix)
    for col in range(count):
        pivot = max(range(col, count), key=lambda row: abs(matrix[row][col]))
        require(abs(matrix[pivot][col]) > 1e-12, 'Singular transform')
        matrix[col], matrix[pivot] = matrix[pivot], matrix[col]
        scale = matrix[col][col]
        matrix[col] = [x / scale for x in matrix[col]]
        for row in range(count):
            if row != col:
                factor = matrix[row][col]
                matrix[row] = [x - factor * y for x, y in zip(matrix[row], matrix[col])]
    return tuple(row[-1] for row in matrix)


def perspective(image, yaw):
    if yaw == 0:
        return image
    w, h = image.size
    delta = abs(yaw) * h * .07
    dest = ([(0, 0), (w, delta), (w, h - delta), (0, h)] if yaw > 0 else
            [(0, delta), (w, 0), (w, h), (0, h - delta)])
    source = [(0, 0), (w, 0), (w, h), (0, h)]
    rows, values = [], []
    for (x, y), (u, v) in zip(dest, source):
        rows.extend(([x, y, 1, 0, 0, 0, -u * x, -u * y],
                     [0, 0, 0, x, y, 1, -v * x, -v * y]))
        values.extend((u, v))
    return image.transform(image.size, Image.Transform.PERSPECTIVE, solve(rows, values), Image.Resampling.BICUBIC)


def render(screens, frame, mode):
    require(mode in MODES and set(screens) == set(SCENES), 'Incomplete fan inputs')
    w, h = SIZE
    pad = 160
    canvas = Image.new('RGBA', (w + pad * 2, h + pad * 2))
    draw = ImageDraw.Draw(canvas)
    # Subtle indigo tonal grounding, intentionally not a filled README card.
    color = (97, 106, 180, 51) if mode == 'dark' else (218, 219, 251, 100)
    draw.ellipse((467 + pad, 94 + pad, 973 + pad, 726 + pad), fill=color)
    for scene, cx, cy, height, angle, yaw in LAYOUT:
        phone = framed(screens[scene], frame)
        phone = phone.resize((round(phone.width * height / phone.height), height), Image.Resampling.LANCZOS)
        phone = perspective(phone, yaw).rotate(angle, Image.Resampling.BICUBIC, expand=True)
        x, y = round(cx + pad - phone.width / 2), round(cy + pad - phone.height / 2)
        shadow = Image.new('L', canvas.size)
        shadow.paste(phone.getchannel('A'), (x + 9, y + 19))
        shadow = shadow.filter(ImageFilter.GaussianBlur(17)).point(lambda alpha: round(alpha * .30))
        layer = Image.new('RGBA', canvas.size, (12, 18, 30, 0))
        layer.putalpha(shadow)
        canvas.alpha_composite(layer)
        canvas.alpha_composite(phone, (x, y))
    bounds = canvas.getchannel('A').getbbox()
    require(bounds and bounds[0] > 0 and bounds[1] > 0 and bounds[2] < canvas.width and bounds[3] < canvas.height,
            'Fan composition clipped')
    layer = canvas.crop(bounds)
    layer.thumbnail((w - 28, h - 28), Image.Resampling.LANCZOS)
    output = Image.new('RGBA', SIZE)
    output.alpha_composite(layer, ((w - layer.width) // 2, (h - layer.height) // 2))
    return output


def prepare(capture_dir, pack_dir, gallery_revision, output):
    screens, frames, proof = read_inputs(capture_dir, pack_dir, gallery_revision)
    require(not output.exists(), 'Choose a new output directory; do not overwrite approved assets')
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        stage = Path(temp)
        proof['outputs'] = {}
        for mode in MODES:
            filename = f'journal-fan-{mode}.webp'
            file = stage / filename
            render(screens[mode], frames[mode], mode).save(file, format='WEBP', quality=93, method=4)
            proof['outputs'][filename] = {'sha256': digest(file.read_bytes()), 'bytes': file.stat().st_size}
        (stage / 'journal-fan-provenance.json').write_text(json.dumps(proof, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
        stage.rename(output)
    return proof


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--capture', type=Path, required=True, help='Exact ios/portrait directory with capture.json')
    parser.add_argument('--pack', type=Path, required=True, help='Exact pack/beta directory with manifest.json and frames')
    parser.add_argument('--gallery-revision', required=True, help='Verified full screenshots branch SHA')
    parser.add_argument('--output', type=Path, required=True, help='New directory for owner-reviewed files')
    args = parser.parse_args()
    proof = prepare(args.capture, args.pack, args.gallery_revision, args.output)
    print(json.dumps(proof['outputs'], ensure_ascii=False))


if __name__ == '__main__':
    main()
