"""Два фирменных постера Journal из экранов первого запуска и тура."""
import json
import math
from pathlib import Path

from PIL import Image, ImageColor, ImageDraw

JOURNEYS = ('first-run', 'interactive-tour')
SOURCES = {
    'first-run': ('welcome-1', 'welcome-2', 'welcome-3', 'welcome-3-ready',
                  'welcome-4', 'welcome-5'),
    'interactive-tour': tuple(f'tour-{i}' for i in range(1, 10)),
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
        ((1253, 1304), 592, 4),
        ((1784, 1294), 650, -5),
    )
    for scene, (center, height, angle) in zip(SOURCES['first-run'], devices, strict=True):
        phone(canvas, pack, f'{mode}/{scene}', mode, center, height, rotation=angle)
    return canvas, 'Первый запуск', (100, 191), 157


def interactive_tour(pack, mode, surface, field, accent, tones):
    from mockups import font, phone, shape
    canvas = Image.new('RGB', (2456, 2256), surface)
    draw = ImageDraw.Draw(canvas)
    lilac, mint, gold = tones
    # One descending, folded route; each stop is intact and directly numbered.
    shape(draw, (-24, 404), [
        (378, 648, 402, 319, 822, 362),
        (1036, 381, 1088, 570, 1328, 541),
        (1800, 479, 1984, 168, 2480, 380),
    ], [(2480, 870), (-24, 946)], tone_mix(surface, field, .85))
    shape(draw, (2480, 1014), [
        (2050, 1261, 1946, 1092, 1504, 1023),
        (1080, 966, 816, 913, 558, 1164),
        (318, 1387, 62, 1190, -24, 1235),
    ], [(-24, 1640), (2480, 1520)], tone_mix(field, mint, .45))
    shape(draw, (-24, 1918), [
        (293, 1616, 620, 1639, 1002, 1855),
        (1336, 2032, 1727, 1755, 1982, 1737),
        (2173, 1722, 2338, 1822, 2480, 1760),
    ], [(2480, 2280), (-24, 2280)], field)
    shape(draw, (1490, 2280), [
        (1660, 2159, 1824, 2095, 2020, 2141),
        (2250, 2190, 2335, 2080, 2480, 2020),
    ], [(2480, 2280)], accent)

    # Expressive numbered stations give direction even when the poster is small.
    rosette(draw, (412, 654), 304, 4, .11, outline=tone_mix(accent, surface, .43), width=6)
    rosette(draw, (1116, 1242), 277, 7, .065, outline=tone_mix(accent, surface, .47), width=6)
    rosette(draw, (2120, 1854), 315, 6, .075, outline=tone_mix(accent, surface, .55), width=6)
    sparkle(draw, (2285, 256), 75, gold)
    sparkle(draw, (1314, 962), 39, field)
    sparkle(draw, (98, 1694), 66, lilac)

    devices = (
        ((330, 611), 560, 7), ((901, 657), 618, -5), ((1736, 568), 583, 7),
        ((682, 1260), 585, -7), ((1240, 1217), 617, 5), ((2070, 1206), 583, -6),
        ((345, 1895), 615, 7), ((1124, 1912), 580, -5), ((1845, 1857), 653, 5),
    )
    marker_tones = (lilac, mint, gold)
    for i, (scene, ((x, y), height, angle)) in enumerate(
            zip(SOURCES['interactive-tour'], devices, strict=True), start=1):
        bx, by = x + 201, y - height // 2 + 57
        tone = marker_tones[(i - 1) % 3]
        marker_ink = "#1B234A" if mode == "light" else "#FCFBFF"
        rosette(draw, (bx, by), 65, 7, .07, fill=tone)
        draw.text((bx, by - 2), str(i), font=font(64, 'black'), fill=marker_ink, anchor='mm')
        phone(canvas, pack, f'{mode}/{scene}', mode, (x, y), height, rotation=angle)
    return canvas, 'Интерактивный тур', (100, 191), 158


def journeys(pack, logo, channel):
    from mockups import MODES, brand, headline, poster_path
    palettes = Path(__file__).resolve().parents[1] / 'icons/artwork_palettes.json'
    palette = json.loads(palettes.read_text(encoding='utf-8'))
    for mode in MODES:
        ui = palette['default'][mode]
        surface, ink = ui['surface'], ui['onSurface']
        field, accent = ui['primaryContainer'], ui['primary']
        # Borrow small accents from the palettes Journal already uses.
        tones = tuple(tone_mix(palette[key][mode]['primaryContainer'], surface, .16)
                      for key in ('purple', 'teal', 'amber'))
        alternate = logo.with_name('logo-dark.png')
        with Image.open(alternate if mode == 'dark' and alternate.is_file() else logo) as image:
            icon = image.convert('RGBA')
        for key, make in zip(JOURNEYS, (first_run, interactive_tour), strict=True):
            canvas, title, origin, size = make(pack, mode, surface, field, accent, tones)
            draw = ImageDraw.Draw(canvas)
            headline(draw, origin, title, size, ink)
            brand(canvas, icon, (origin[0], 64), ink, field,
                  ui['onPrimaryContainer'], channel == 'beta')
            canvas.save(pack / poster_path(key, mode), quality=94, method=4)
