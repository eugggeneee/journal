"""Build the owner-selected README fan only from the verified stable gallery.

The staged gallery must already contain the release's lossless iOS frames
and checked build information. Publication includes its two rendered images,
provenance and the gallery manifest in the existing atomic owner handoff.
"""
from __future__ import annotations

import hashlib
import io
import json
from pathlib import Path
import re
import tempfile

from app_release import TAGS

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

SCHEMA = 'journal-readme-fan-v2'
PROVENANCE = 'mockups/journal-fan-provenance.json'
OUTPUTS = {f'mockups/journal-fan-{mode}.webp' for mode in MODES}
FILES = OUTPUTS | {PROVENANCE}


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


def input_names():
    return {f'frames/iphone-{mode}.png' for mode in MODES} | {
        f'ios/{mode}/{scene}-raw.webp' for scene in SCENES for mode in MODES}


def checked_bytes(path, expected):
    require(isinstance(expected, str) and DIGEST.fullmatch(expected), f'Missing digest: {path.name}')
    data = path.read_bytes()
    require(digest(data) == expected, f'Unexpected image bytes: {path.name}')
    return data


def binding(root, manifest, tag, commit):
    require(isinstance(tag, str) and TAGS['stable'].fullmatch(tag), 'Expected released stable tag')
    require(isinstance(commit, str) and SHA.fullmatch(commit), 'Invalid release source')
    require(manifest.get('channel') == 'stable' and manifest.get('tag') == tag and
            manifest.get('commit') == commit, 'Gallery belongs to a different release or channel')
    build_path = root / 'build.json'
    build = read_json(build_path)
    require(manifest.get('buildSHA256') == digest(build_path.read_bytes()) and
            build.get('version') == tag[1:] and build.get('commit') == commit and
            isinstance(build.get('buildNumber'), str) and build['buildNumber'].isdigit(),
            'Gallery build identity mismatch')
    device = manifest.get('devices', {}).get('ios', {})
    require(device.get('environment') == 'iOS Simulator' and device.get('model') == 'iPhone 17' and
            (device.get('width'), device.get('height')) == (1206, 2622) and
            manifest.get('group') == '0000', 'Expected published iPhone 17 simulator gallery')
    require(set(SCENES).issubset(manifest.get('scenes', [])), 'Missing stable scenes')
    files = manifest.get('files', {})
    sources = {}
    for name in sorted(input_names()):
        expected = files.get(name)
        require(isinstance(expected, str) and DIGEST.fullmatch(expected), f'Missing digest: {name}')
        sources[name] = expected
    return {
        'schema': SCHEMA, 'channel': 'stable', 'tag': tag, 'source': commit,
        'buildNumber': build['buildNumber'], 'buildSHA256': manifest['buildSHA256'],
        'device': device, 'sources': sources, 'layout': 'whole-journal',
        'scenes': list(SCENES),
        'themes': {'light': 'standard-light / white frame', 'dark': 'standard-dark / black frame'},
        'outputSize': list(SIZE),
    }


def verified_image(path, expected, *, screenshot):
    from PIL import Image

    data = checked_bytes(path, expected)
    with Image.open(io.BytesIO(data)) as original:
        original.load()
        if screenshot:
            require(original.format == 'WEBP' and data[12:16] == b'VP8L' and original.mode in ('RGB', 'RGBA'),
                    f'Expected published raw WebP: {path.name}')
        else:
            require(original.format == 'PNG' and original.mode == 'RGBA',
                    f'Expected iPhone frame PNG: {path.name}')
        image = original.convert('RGBA')
    alpha = image.getchannel('A')
    if screenshot:
        require(image.size == (1206, 2622) and alpha.getextrema() == (255, 255),
                'Unexpected native portrait geometry')
    else:
        require(image.size == (782, 1568) and alpha.getextrema() == (0, 255) and alpha.getpixel((0, 0)) == 0,
                'Unexpected iPhone 17 frame geometry')
    return image


def framed(raw, housing):
    from PIL import Image, ImageDraw, ImageFilter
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
    from PIL import Image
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
    from PIL import Image, ImageDraw, ImageFilter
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



def generate(root, manifest, tag, commit):
    """Add all three files to a private pack. No file is published here."""
    proof = binding(root, manifest, tag, commit)
    require(not any((root / name).exists() or (root / name).is_symlink() for name in FILES),
            'Refusing to overwrite an existing verified fan')
    screens, frames = {}, {}
    for mode in MODES:
        screens[mode] = {}
        path = f'frames/iphone-{mode}.png'
        frames[mode] = verified_image(root / path, proof['sources'][path], screenshot=False)
        for scene in SCENES:
            path = f'ios/{mode}/{scene}-raw.webp'
            screens[mode][scene] = verified_image(root / path, proof['sources'][path], screenshot=True)
    # Work off-pack until both images and their provenance have been written.
    with tempfile.TemporaryDirectory(dir=root.parent) as temp:
        stage = Path(temp)
        proof['outputs'] = {}
        for mode in MODES:
            rel = f'mockups/journal-fan-{mode}.webp'
            file = stage / Path(rel).name
            render(screens[mode], frames[mode], mode).save(file, format='WEBP', quality=93, method=4)
            proof['outputs'][rel] = {'sha256': digest(file.read_bytes()), 'bytes': file.stat().st_size}
        (stage / Path(PROVENANCE).name).write_text(json.dumps(proof, ensure_ascii=False, indent=2) + '\n',
                                                   encoding='utf-8')
        for rel in sorted(FILES):
            (root / rel).parent.mkdir(parents=True, exist_ok=True)
            (stage / Path(rel).name).rename(root / rel)
    return {rel: digest((root / rel).read_bytes()) for rel in sorted(FILES)}


def validate(root, manifest, tag, commit):
    """Data-only provenance validation: no renderer on the publication runner."""
    try:
        expected = binding(root, manifest, tag, commit)
        proof = read_json(root / PROVENANCE)
        files = manifest['files']
        expected['outputs'] = {}
        for rel in sorted(OUTPUTS):
            data = checked_bytes(root / rel, files.get(rel))
            require(0 < len(data) < 400_000, 'Unexpected fan size')
            expected['outputs'][rel] = {'sha256': files[rel], 'bytes': len(data)}
        checked_bytes(root / PROVENANCE, files.get(PROVENANCE))
        # Sources must match the stable pack byte-for-byte, not merely its labels.
        for rel, sha in expected['sources'].items():
            checked_bytes(root / rel, sha)
        return proof == expected
    except (OSError, KeyError, TypeError, ValueError):
        return False
