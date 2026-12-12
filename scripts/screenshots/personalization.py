"""One expressive five-finish composition built from Journal home captures."""
import json
from pathlib import Path

from PIL import Image, ImageColor, ImageDraw


# Render the outer wings first, then the shoulders and centre. Each screen keeps
# its own contrast and palette; no tinting or stretching of the captures.
# None follows the poster appearance; the two mono screens stay fixed.
DEVICES = (
    ('lavender', None, 'purple', (355, 900), 630, 17),
    ('dark', 'dark', 'mono', (1718, 942), 640, -17),
    ('sage', None, 'teal', (667, 783), 705, 9),
    ('light', 'light', 'mono', (1417, 802), 714, -9),
    ('mist-blue', None, 'lightBlue', (1036, 790), 832, 0),
)


def mix(first, second, amount):
    a, b = ImageColor.getrgb(first), ImageColor.getrgb(second)
    return tuple(round(x + (y - x) * amount) for x, y in zip(a, b))


def personalization(pack, logo, channel, palette_id='default', single_palette=False):
    # Call-time import keeps the individual poster builder usable on its own.
    from mockups import brand, headline, phone, poster_path, shape

    palette_path = Path(__file__).resolve().parents[1] / 'icons/artwork_palettes.json'
    palette = json.loads(palette_path.read_text(encoding='utf-8'))
    (pack / 'mockups').mkdir(exist_ok=True)
    for mode in ('light', 'dark'):
        ui = palette[palette_id][mode]
        surface, ink = ui['surface'], ui['onSurface']
        field, accent = ui['primaryContainer'], ui['primary']
        violet = palette['purple'][mode]['primaryContainer']
        sage = palette['teal'][mode]['primaryContainer']
        canvas = Image.new('RGB', (2080, 1330), surface)
        draw = ImageDraw.Draw(canvas)

        # A continuous wave lifts the left shoulder and folds behind the right.
        shape(draw, (-24, 989), [
            (262, 963, 262, 519, 592, 498),
            (800, 484, 834, 736, 1088, 736),
            (1460, 736, 1532, 410, 1878, 420),
            (1984, 420, 2078, 468, 2104, 499),
        ], [(2104, 1354), (-24, 1354)], field)
        shape(draw, (-24, 1128), [
            (246, 1158, 284, 893, 540, 933),
            (780, 970, 817, 1230, 1104, 1230),
            (1422, 1230, 1532, 1010, 1742, 1018),
            (1888, 1018, 1996, 1114, 2104, 1031),
        ], [(2104, 1354), (-24, 1354)], mix(field, accent, .55))
        shape(draw, (-42, 1330), [
            (74, 1285, 194, 1299, 312, 1206),
            (438, 1106, 567, 1094, 704, 1169),
            (808, 1225, 841, 1309, 1040, 1354),
        ], [(-42, 1354)], violet)
        shape(draw, (1280, 1354), [
            (1432, 1276, 1566, 1253, 1678, 1168),
            (1844, 1042, 2040, 1168, 2104, 1132),
        ], [(2104, 1354)], sage)

        devices = ((
            ('light', 'light', 'default', (785, 816), 810, 8),
            ('dark', 'dark', 'default', (1305, 794), 805, -8),
        ) if single_palette else DEVICES)
        for finish, fixed_mode, theme, center, height, angle in devices:
            source_mode = fixed_mode or mode
            phone(canvas, pack, f'{source_mode}/home-{theme}', finish,
                  center, height, rotation=angle)

        alternate = logo.with_name('logo-dark.png')
        with Image.open(alternate if mode == 'dark' and alternate.is_file() else logo) as source:
            icon = source.convert('RGBA')
        brand(canvas, icon, (96, 64), ink, field, ui['onPrimaryContainer'], channel == 'beta')
        headline(draw, (96, 197), 'Персонализация', 155, ink)
        canvas.save(pack / poster_path('personalization', mode), quality=94, method=4)
