"""Reproducible landscape hardware and product composition; no screenshots embedded."""
import json
from math import sqrt
from hashlib import sha256
from functools import lru_cache
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps

from landscape_spec import (
    COMPACT_MODE, COMPACT_POSTER, COMPACT_SCENES, FRAME_SOURCE, IPAD_FINISHES,
    IPAD_FRAME_ROOT, MODES, POSTER_SIZE, PROFILES, SCENES, device,
)
from mockups import artwork_palettes, brand, font, frame_layers, headline, shape

PAD = 26


def mix(a, b, step):
    return tuple(round(left + (right-left)*step) for left, right in zip(a, b))


@lru_cache(maxsize=5)
def ipad_layers(finish):
    geometry = json.loads(FRAME_SOURCE.read_text(encoding='utf-8'))
    w, h = geometry['panelPixels']
    if (w, h) != (PROFILES['ipad']['width'], PROFILES['ipad']['height']):
        raise ValueError('The frame must match the captured iPad model and its native panel.')
    sx, sy = w / geometry['panelMillimeters'][0], h / geometry['panelMillimeters'][1]
    bw, bh = (round(geometry['bodyMillimeters'][0]*sx), round(geometry['bodyMillimeters'][1]*sy))
    if geometry['model'] != PROFILES['ipad']['model'] or bw < w or bh < h:
        raise ValueError('The frame must match the captured iPad model.')
    edge, rim, mid, light = [tuple(x) for x in geometry['finishes'][finish]]
    size = (bw + 2 * PAD, bh + 2 * PAD)
    housing = Image.new('RGBA', size)
    draw = ImageDraw.Draw(housing)
    x0 = y0 = PAD
    x1, y1 = PAD + bw - 1, PAD + bh - 1
    # In UIKit landscape-right the Touch ID key sits on the left short edge;
    # the separate volume rockers start along the long upper edge.
    radius = geometry['bodyCornerRadius']
    center, length = geometry['topButtonMillimeters']
    # Follow the outside of the quarter-circle where Touch ID reaches the bend.
    for j in range(round((center-length/2)*sy), round((center+length/2)*sy)+1):
        inset = radius-round(sqrt(radius**2 - max(0, radius-j)**2))
        draw.line((x0+inset-6,y0+j,x0+inset+6,y0+j), fill=edge)
        draw.line((x0+inset-4,y0+j,x0+inset-2,y0+j), fill=mid)
    buttons = []
    for center, length in geometry['volumeButtonsMillimeters']:
        buttons.append((x0+round((center-length/2)*sx), y0-5,
                        x0+round((center+length/2)*sx), y0+4))
    for rect in buttons:
        draw.rounded_rectangle(rect, radius=5, fill=edge)
        l,t,r,b = rect
        draw.rounded_rectangle((l+2,t+1,r-2,b-2), radius=3, fill=mid)
    draw.rounded_rectangle((x0,y0,x1,y1), radius=radius, fill=edge)
    for inset, tint in [(2,rim),(5,light),(8,mid),(12,edge),(15,(12,13,16)),(19,(9,10,12))]:
        draw.rounded_rectangle((x0+inset,y0+inset,x1-inset,y1-inset), radius=radius-inset, fill=tint)
    # Horizontal reflection across the chamfer (clipped to the outer housing).
    shine = Image.new('RGBA', size)
    s = ImageDraw.Draw(shine)
    for x in range(x0+radius, x1-radius):
        step = 1 - abs((x-x0)/bw - .36)
        s.line((x,y0+6,x,y0+7), fill=(*mix(rim, light, step), round(155*step)))
        s.point((x,y1-6), fill=(*edge, 132))
    housing.alpha_composite(shine)
    # The A16 front camera is on the long edge, outside the display aperture.
    draw = ImageDraw.Draw(housing)
    cx, cy = size[0]//2, (size[1]-h)//4+PAD//2
    for r, color in [(20,(18,19,23)),(15,(3,4,8)),(11,(16,24,39)),(6,(26,49,71)),(3,(102,119,145))]:
        draw.ellipse((cx-r,cy-r,cx+r,cy+r),fill=color)
    draw.ellipse((cx-6,cy-7,cx-3,cy-4),fill=(145,162,183))
    for dx, r in [(-70,4),(-136,7)]:
        draw.ellipse((cx+dx-r,cy-r,cx+dx+r,cy+r),fill=(16,18,24))
    left, top = (size[0]-w)//2, (size[1]-h)//2
    # Supersample the aperture; keep exact native screen coordinates.
    mask = Image.new('L', (w*2, h*2))
    ImageDraw.Draw(mask).rounded_rectangle((0,0,w*2-1,h*2-1),
        radius=geometry['displayCornerRadius']*2, fill=255)
    mask = mask.resize((w,h), Image.Resampling.LANCZOS)
    opening = Image.new('L', size)
    opening.paste(mask, (left,top))
    housing.putalpha(ImageChops.subtract(housing.getchannel('A'), opening))
    return housing, opening, (left,top)


@lru_cache(maxsize=5)
def iphone_layers(finish):
    # The established frame was created for portrait. Rotate the exact same
    # opening, hardware controls and Dynamic Island so they stay aligned.
    housing, mask, (left, top) = frame_layers(finish, 1206, 2622)
    return (housing.transpose(Image.Transpose.ROTATE_90),
            mask.transpose(Image.Transpose.ROTATE_90),
            (top, housing.width-left-1206))


def framed(raw, model, finish):
    expected = device(model)
    if raw.size != (expected['width'], expected['height']):
        raise ValueError(f"{expected['model']}: native screen size mismatch: {raw.size}")
    housing, mask, origin = ipad_layers(finish) if model == 'ipad' else iphone_layers(finish)
    if model == 'ipad':
        result = housing.copy()
        left, top = origin
        bounds = (left, top, left + raw.width, top + raw.height)
        # Fill microscopic antialias transitions against black glass, not air.
        result.putalpha(ImageChops.lighter(housing.getchannel('A'),
                                           mask.point(lambda a: 255 if a else 0)))
        result.paste(raw, origin, mask.crop(bounds))
        return result
    crop = Image.new('RGBA', housing.size)
    crop.paste(raw, origin)
    crop.putalpha(mask)
    return Image.alpha_composite(crop, housing)


def poster(pack, logo, mode, channel, palette='default', *, layers=None, destination=None):
    scheme = artwork_palettes()[palette][mode]
    field, ink = scheme['surface'], scheme['onSurface']
    canvas = Image.new('RGB', POSTER_SIZE, field)
    draw = ImageDraw.Draw(canvas)
    if layers is None:
        with Image.open(logo) as image:
            brand(canvas, image.convert('RGBA'), (112,99), ink, scheme['primaryContainer'],
                  scheme['onPrimaryContainer'], channel == 'beta')
        headline(draw, (112,257), 'Расписание', 166, ink)
        headline(draw, (112,414), 'на широком', 166, ink)
        headline(draw, (112,571), 'экране', 166, ink)
        draw.text((120, 795), 'iPad и iPhone\nв альбомной ориентации',
                  font=font(52,'medium'), fill=ink)
        draw.rounded_rectangle((1235,108,2430,1390), 300, fill=scheme['primaryContainer'])
        draw.rounded_rectangle((110,1000,1118,1502), 206, fill=scheme['secondaryContainer'])
    else:
        # Same two soft sweeps and colour roles as the overview artwork,
        # widened to hold the side-by-side landscape devices.
        shape(draw, (-16, 1040), [
            (515, 1048, 586, 455, 1330, 455),
            (1850, 455, 2204, 800, 2576, 630),
        ], [(2576, 1756), (-16, 1756)], scheme['primaryContainer'])
        shape(draw, (1002, 1756), [
            (1398, 1756, 1540, 1525, 1805, 1488),
            (2112, 1410, 2376, 1472, 2576, 1184),
        ], [(2576, 1756)], scheme['primary'])
        dark_logo = logo.with_name('logo-dark.png')
        with Image.open(dark_logo if mode == 'dark' and dark_logo.is_file() else logo) as image:
            brand(canvas, image.convert('RGBA'), (112,99), ink, scheme['primaryContainer'],
                  scheme['onPrimaryContainer'], channel == 'beta')
        headline(draw, (112,246), 'Landscape - режим', 184, ink)

    def install(model, scene, location, limits):
        if layers is None:
            path = pack / f'ios-landscape/{model}/{mode}/{scene}-framed.webp'
            with Image.open(path) as frame:
                layer = ImageOps.contain(frame.convert('RGBA'), limits, Image.Resampling.LANCZOS)
        else:
            layer = ImageOps.contain(layers[model], limits, Image.Resampling.LANCZOS)
        x,y = location
        shadow = Image.new('L', canvas.size)
        shadow.paste(layer.getchannel('A'), (x+5,y+22))
        shadow = shadow.filter(ImageFilter.GaussianBlur(24)).point(lambda a: round(a*.25))
        canvas.paste((11,13,24), mask=shadow)
        canvas.paste(layer, (x,y), layer)

    if layers is None:
        install('ipad', 'schedule', (913, 539), (1485, 1070))
        install('iphone', 'home', (117, 1028), (1210, 620))
    else:
        install('ipad', 'schedule', (972, 505), (1460, 1040))
        install('iphone', 'home', (124, 962), (1280, 600))
    if layers is None:
        draw = ImageDraw.Draw(canvas)
        draw.text((127, 1650), 'iPhone 17', font=font(36,'bold'), fill=ink)
        draw.text((2410, 1650), 'iPad (A16)', font=font(36,'bold'), fill=ink, anchor='ra')
    canvas.save(pack / (destination or f'mockups/landscape-{mode}.webp'), quality=94, method=4)


def build(source, output, logo, channel):
    for model in PROFILES:
        directory = source / 'landscape' / model
        if json.loads((directory / 'device.json').read_text(encoding='utf-8')) != device(model):
            raise ValueError(f'Некорректная нативная метка устройства: {model}')
        for mode in MODES:
            captures = directory / mode
            if {p.stem for p in captures.glob('*.png')} != set(SCENES):
                raise ValueError(f'Неполная альбомная съёмка {model}/{mode}')
            target = output / 'ios-landscape' / model / mode
            target.mkdir(parents=True)
            shell = (ipad_layers if model == 'ipad' else iphone_layers)(mode)[0]
            shell.save(output / 'frames' / f'{model}-landscape-{mode}.png', optimize=True)
            for scene in SCENES:
                with Image.open(captures / (scene+'.png')) as png:
                    raw = png.convert('RGB')
                if raw.getbbox() is None:
                    raise ValueError(f'Пустой альбомный снимок: {model}/{mode}/{scene}')
                layer = framed(raw, model, mode)
                raw.save(target / f'{scene}-raw.webp', lossless=True, method=2)
                layer.save(target / f'{scene}-framed.webp', quality=94, method=3)
    for mode in MODES:
        poster(output, logo, mode, channel)



def build_compact(source, output, logo, channel):
    layers, captures = {}, {}
    for model, scene in COMPACT_SCENES.items():
        directory = source / 'landscape' / model
        if json.loads((directory / 'device.json').read_text(encoding='utf-8')) != device(model):
            raise ValueError(f'Некорректная нативная метка устройства: {model}')
        source_png = directory / COMPACT_MODE / f'{scene}.png'
        with Image.open(source_png) as png:
            if png.format != 'PNG':
                raise ValueError(f'Требуется исходный снимок Simulator: {model}')
            raw = png.convert('RGB')
        if raw.getbbox() is None:
            raise ValueError(f'Пустой альбомный снимок: {model}/{scene}')
        layers[model] = framed(raw, model, COMPACT_MODE)
        captures[model] = {'scene': scene, 'sha256': sha256(source_png.read_bytes()).hexdigest()}
    (output / 'mockups').mkdir(parents=True, exist_ok=True)
    poster(output, logo, COMPACT_MODE, channel, layers=layers, destination=COMPACT_POSTER)
    frame_dir = output / IPAD_FRAME_ROOT
    entries = {}
    for finish, original in IPAD_FINISHES.items():
        shell, _, (x, y) = ipad_layers(original)
        w, h = PROFILES['ipad']['width'], PROFILES['ipad']['height']
        for orientation, image, opening in (
            ('landscape', shell, (x, y, w, h)),
            ('portrait', shell.transpose(Image.Transpose.ROTATE_270), (shell.height-y-h, x, h, w)),
        ):
            target = frame_dir / orientation / f'{finish}.png'
            target.parent.mkdir(parents=True, exist_ok=True)
            image.save(target, optimize=True)
            entries[target.relative_to(frame_dir).as_posix()] = {
                'canvas': list(image.size), 'aperture': list(opening),
                'sha256': sha256(target.read_bytes()).hexdigest(),
            }
    geometry = json.loads(FRAME_SOURCE.read_text(encoding='utf-8'))
    manifest = {'model': geometry['model'], 'specification': geometry['specification'],
                'dimensionalDrawing': geometry['dimensionalDrawing'], 'files': entries}
    (frame_dir / 'manifest.json').write_text(json.dumps(manifest, indent=2)+'\n', encoding='utf-8')
    return {'mode': COMPACT_MODE, 'captures': captures}
