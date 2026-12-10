"""Generate color variants of the neutral iPhone gallery shell.

The repository's original light/dark artwork has no device/source metadata.
These are approximations of the regular iPhone 17 finishes, not Apple product
art or color values: https://www.apple.com/iphone-17/specs/.
"""
import argparse
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

FRAMES = Path(__file__).with_name('frames')
# Mid-tone and main highlight for the three painted-metal mockups.
FINISH_TONES = {
    'mist-blue': ((104, 132, 150), (177, 200, 214)),
    'sage': ((101, 129, 111), (175, 198, 180)),
    'lavender': ((126, 112, 156), (208, 192, 230)),
}


def metal_mask(frame):
    # Grow a mask from outside the shell, never from the display opening.
    alpha = frame.getchannel('A')
    outside = alpha.point(lambda value: 255 if value < 128 else 0)
    ImageDraw.floodfill(outside, (0, 0), 128)
    outside = outside.point(lambda value: 255 if value == 128 else 0)
    edge = outside.filter(ImageFilter.MaxFilter(29)).filter(ImageFilter.GaussianBlur(2))
    # Keep the transparent RGB and the dark glass line/camera unchanged.
    ramp = frame.convert('L').point(lambda value: min(255, max(0, (value - 26) * 9)))
    return ImageChops.multiply(ImageChops.multiply(edge, ramp), alpha.point(
        lambda value: 255 if value != 0 else 0
    ))


def recolor(frame, mask, tone):
    middle, highlight = tone
    knots = (0, 32, 132, 226, 255)
    gray = frame.convert('L')

    def transform(value, channel):
        stops = (0, 32, middle[channel], highlight[channel], 250)
        for i in range(len(knots) - 1):
            if value <= knots[i + 1]:
                t = (value - knots[i]) / (knots[i + 1] - knots[i])
                return round(stops[i] * (1 - t) + stops[i + 1] * t)
        raise ValueError(value)

    tinted = Image.merge('RGB', tuple(
        gray.point([transform(value, channel) for value in range(256)])
        for channel in range(3)
    ))
    result = Image.composite(tinted, frame.convert('RGB'), mask)
    result.putalpha(frame.getchannel('A'))
    return result


def color_frames(directory):
    """Write all five usable PNGs without dirtying the source checkout."""
    directory.mkdir(parents=True, exist_ok=True)
    for name in ('light', 'dark'):
        filename = f'iphone-{name}.png'
        (directory / filename).write_bytes((FRAMES / filename).read_bytes())
    for name in FINISH_TONES:
        shell(name).save(directory / f'iphone-{name}.png', optimize=True)


def shell(name):
    """Load a base frame, or derive a color without touching the camera/glass."""
    filename = 'light' if name in FINISH_TONES else name
    with Image.open(FRAMES / f'iphone-{filename}.png') as source:
        frame = source.convert('RGBA')
    if name in FINISH_TONES:
        return recolor(frame, metal_mask(frame), FINISH_TONES[name])
    return frame


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path, help='directory for the five finished PNGs')
    color_frames(parser.parse_args().output.resolve())
