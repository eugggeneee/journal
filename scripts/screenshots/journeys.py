"""Фирменный постер Journal из экранов первого запуска."""
import json
import math
from pathlib import Path

from PIL import Image, ImageColor, ImageDraw

SOURCES = {
    'first-run': ('welcome-1', 'welcome-2', 'intro-schedule', 'intro-records',
                  'welcome-3', 'welcome-3-ready', 'welcome-4'),
}


def tone_mix(first, second, amount):
    colors = [ImageColor.getrgb(value) if isinstance(value, str) else value
              for value in (first, second)]
    return tuple(round(a + (b - a) * amount) for a, b in zip(*colors, strict=True))


def rosette(draw, center, radius, petals, beat, *, fill=None, outline=None, width=1):
    """A soft cookie/flower silhouette, intentionally without sharp tips."""
    x, y = center
    points = []
    for i in range(240):
        angle = i * math.tau / 240
        r = radius * (1 + beat * math.cos(petals * angle))
        points.append((x + math.cos(angle) * r, y + math.sin(angle) * r))
    if fill is not None:
        draw.polygon(points, fill=fill)
    if outline is not None:
        draw.line(points + points[:1], fill=outline, width=width, joint='curve')


def sparkle(draw, center, radius, tone):
    rosette(draw, center, radius, 4, .25, fill=tone)


def first_run(pack, mode, surface, field, accent, tones):
    from mockups import phone, shape
    canvas = Image.new('RGB', (2520, 1640), surface)
    draw = ImageDraw.Draw(canvas)
    lilac, mint, gold = tones
    # A giant off-centre flower opens the sequence. Two sweeps meet on the right
    # like overlapping pages, carrying every further step without cropping it.
    rosette(draw, (391, 924), 652, 6, .065, outline=tone_mix(surface, field, .86), width=5)
    rosette(draw, (391, 924), 595, 6, .065, outline=field, width=7)
    rosette(draw, (391, 924), 534, 6, .065, fill=field)
    shape(draw, (550, 1664), [
        (772, 1466, 730, 833, 1078, 770),
        (1341, 730, 1460, 1024, 1680, 930),
        (1982, 802, 2100, 129, 2544, 342),
    ], [(2544, 1664)], tone_mix(surface, field, .68))
    shape(draw, (760, 1664), [
        (1100, 1580, 1368, 1250, 1610, 1267),
        (1855, 1287, 2070, 1435, 2544, 1042),
    ], [(2544, 1664)], field)
    shape(draw, (1710, 1664), [
        (1890, 1497, 2070, 1505, 2280, 1384),
        (2380, 1323, 2465, 1295, 2544, 1305),
    ], [(2544, 1664)], accent)
    draw.ellipse((1788, 386, 2406, 1004), outline=tone_mix(surface, accent, .45), width=6)
    rosette(draw, (274, 1455), 108, 4, .14, fill=mint)
    rosette(draw, (2432, 1064), 114, 8, .06, fill=lilac)
    rosette(draw, (891, 420), 93, 7, .075, fill=gold)
    sparkle(draw, (813, 1435), 45, accent)
    sparkle(draw, (1826, 1018), 31, gold)
    sparkle(draw, (2415, 231), 46, field)

    # Main greeting plus two architectural tiers; no phones cover one another.
    devices = (
        ((420, 925), 1100, -6),
        ((1100, 639), 638, 8),
        ((1484, 583), 621, 1),
        ((1904, 613), 626, -7),
        ((1030, 1304), 592, 4),
        ((1498, 1294), 628, -5),
        ((1940, 1294), 600, 4),
    )
    for scene, (center, height, angle) in zip(SOURCES['first-run'], devices, strict=True):
        phone(canvas, pack, f'{mode}/{scene}', mode, center, height, rotation=angle)
    return canvas, 'Первый запуск', (100, 191), 157


def journeys(pack, logo, channel, palette_id='default'):
    from mockups import MODES, brand, headline, poster_path
    palettes = Path(__file__).resolve().parents[1] / 'icons/artwork_palettes.json'
    palette = json.loads(palettes.read_text(encoding='utf-8'))
    for mode in MODES:
        ui = palette[palette_id][mode]
        surface, ink = ui['surface'], ui['onSurface']
        field, accent = ui['primaryContainer'], ui['primary']
        # Borrow small accents from the palettes Journal already uses.
        tones = tuple(tone_mix(palette[key][mode]['primaryContainer'], surface, .16)
                      for key in ('purple', 'teal', 'amber'))
        alternate = logo.with_name('logo-dark.png')
        with Image.open(alternate if mode == 'dark' and alternate.is_file() else logo) as image:
            icon = image.convert('RGBA')
        canvas, title, origin, size = first_run(pack, mode, surface, field, accent, tones)
        draw = ImageDraw.Draw(canvas)
        headline(draw, origin, title, size, ink)
        brand(canvas, icon, (origin[0], 64), ink, field,
              ui['onPrimaryContainer'], channel == 'beta')
        canvas.save(pack / poster_path('first-run', mode), quality=94, method=4)
