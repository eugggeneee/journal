"""Editorial personalization spread built from five real Journal home-screen captures."""
import json
from pathlib import Path

from PIL import Image, ImageColor, ImageDraw


# Finish order, matching Journal home scene, visible caption, and quiet visual rhythm.
SWATCHES = {'lavender': '#c6b7dd', 'sage': '#a5bba4', 'mist-blue': '#a4bfce',
            'light': '#f3f1ec', 'dark': '#353639'}

DEVICES = (
    ('lavender', 'light', 'purple', 'Лавандовый', 402, 744, 'arch'),
    ('sage', 'light', 'teal', 'Шалфейный', 438, 710, 'wave'),
    ('mist-blue', 'light', 'lightBlue', 'Туманно-голубой', 367, 782, 'bubble'),
    ('light', 'light', 'mono', 'Белый', 438, 710, 'wave'),
    ('dark', 'dark', 'mono', 'Чёрный', 402, 744, 'arch'),
)


def mix(first, second, amount):
    a, b = ImageColor.getrgb(first), ImageColor.getrgb(second)
    return tuple(round(x + (y - x) * amount) for x, y in zip(a, b))


def tracked(draw, x, y, text, face, color, gap=3):
    """Letterspaced microtype; regular captions keep the face's normal kerning."""
    for char in text:
        draw.text((round(x), y), char, font=face, fill=color, anchor='lt')
        x += face.getlength(char) + gap


def halo(draw, cx, cy, radius, color):
    # Small four-lobed seed shape with rounded tips, an echo of the variable forms.
    r, a = radius, radius * .36
    points = (
        (cx, cy-r), (cx+a, cy-a), (cx+r, cy), (cx+a, cy+a),
        (cx, cy+r), (cx-a, cy+a), (cx-r, cy), (cx-a, cy-a),
    )
    draw.polygon(points, fill=color)


def personalization(pack, logo, channel):
    # Delay the import: the existing mockup module calls this function after it
    # renders the ordinary poster series and is fully initialized by then.
    from mockups import brand, font, headline, phone, shape

    palette_path = Path(__file__).resolve().parents[1] / 'icons/artwork_palettes.json'
    palette = json.loads(palette_path.read_text(encoding='utf-8'))
    (pack / 'mockups').mkdir(exist_ok=True)
    for mode in ('light', 'dark'):
        ui = palette['default'][mode]
        surface, ink, soft = ui['surface'], ui['onSurface'], ui['onSurfaceVariant']
        accent = ui['primary']
        canvas = Image.new('RGB', (2160, 1440), surface)
        draw = ImageDraw.Draw(canvas)
        alternate = logo.with_name('logo-dark.png')
        with Image.open(alternate if mode == 'dark' and alternate.is_file() else logo) as source:
            icon = source.convert('RGBA')
        brand(canvas, icon, (95, 62), ink, ui['primaryContainer'],
              ui['onPrimaryContainer'], channel == 'beta')
        headline(draw, (92, 178), 'Персонализация', 162, ink)
        draw.text((101, 343), 'Один Journal. Пять настроений.', font=font(43, 'medium'),
                  anchor='lt', fill=soft)
        tracked(draw, 1824, 97, 'iPHONE 17', font(28, 'bold'), soft, 4)
        draw.line((1770, 146, 2059, 146), fill=mix(surface, soft, .33), width=2)
        draw.text((2059, 166), '05', font=font(105, 'black'), fill=accent, anchor='rt')
        halo(draw, 1779, 231, 16, accent)

        # A continuous underlay makes the five bases read as a single composition.
        rail = mix(surface, ui['primaryContainer'], .32)
        draw.rounded_rectangle((56, 1031, 2104, 1220), 95, fill=rail)
        for i, (finish, source_mode, theme, title, top, height, style) in enumerate(DEVICES):
            cx = 278 + i * 401
            src = palette[theme][source_mode]
            # The forms stand behind (rather than tint) the app captures. Offset
            # comparable shades in each gallery mode to keep all five distinct.
            sample = src['primary']
            stage_tone = palette[theme][mode]['primaryContainer']
            stage = mix(stage_tone, sample, .19 if mode == 'light' else .14)
            back_top = top + 64
            l, r = cx - 186, cx + 186
            if style == 'arch':
                draw.rounded_rectangle((l, back_top, r, 1203), 180, fill=stage)
            elif style == 'bubble':
                draw.rounded_rectangle((l, back_top + 14, r, 1203), 120, fill=stage)
            else:
                direction = 1 if i == 1 else -1
                peak = cx + 64 * direction
                shape(draw, (l, back_top + 180), [
                    (l, back_top + 75, peak - 109, back_top + 38, peak, back_top + 38),
                    (r - 25, back_top + 38, r, back_top + 101, r, back_top + 200),
                    (r, 1114, r + 5, 1203, r - 105, 1203),
                    (cx + 17, 1203, cx - 14, 1203, l + 106, 1203),
                    (l + 28, 1203, l, 1150, l, 1052),
                ], [], stage)
            phone(canvas, pack, f'{source_mode}/home-{theme}', finish,
                  (cx, top + height // 2 + 34), height)
            draw.ellipse((cx-9, 1261, cx+9, 1279), fill=SWATCHES[finish],
                         outline=mix(surface, ink, .48), width=2)
            draw.text((cx, 1314), title, font=font(38, 'bold'), fill=ink, anchor='mt')
        # Short bookend rules stay outside the devices and leave the captions air.
        divider = mix(surface, soft, .30)
        draw.line((96, 1382, 502, 1382), fill=divider, width=2)
        draw.line((1658, 1382, 2064, 1382), fill=divider, width=2)
        phrase = 'ПАЛИТРЫ ПРИЛОЖЕНИЯ'
        face = font(22, 'medium')
        text_width = sum(face.getlength(ch) + 3 for ch in phrase) - 3
        tracked(draw, (canvas.width - text_width) / 2, 1372, phrase, face, soft)
        filename = 'personalization-dark.webp' if mode == 'dark' else 'personalization.webp'
        canvas.save(pack / 'mockups' / filename, quality=94, method=4)
