"""Generate transparent Pixel Tablet shells using Android Studio's native layout."""
from functools import lru_cache
import hashlib
import json
from pathlib import Path
import shutil
import sys

from PIL import Image, ImageChops, ImageDraw, ImageOps

from gallery_spec import FRAMES

ROOT = FRAMES / 'pixel-tablet'
DISPLAY = (119, 117, 2560, 1600)
FINISHES = ('porcelain', 'hazel', 'rose')
REFERENCE = 'https://support.google.com/googlepixeltablet/answer/13555146?hl=en'


@lru_cache(maxsize=3)
def shell(finish):
    if finish not in FINISHES:
        raise ValueError(f'Unknown Pixel Tablet finish: {finish}')
    with Image.open(ROOT / 'back.webp') as image:
        body = image.convert('RGBA')
    if body.size != (2798, 1837):
        raise ValueError('Unexpected Pixel Tablet housing')
    if finish == 'porcelain':
        return body
    # The anodized rim is warmer than the front glass in the original artwork.
    # Preserve its edge coverage, directional highlights, camera and ambient sensor.
    r, g, b, alpha = body.split()
    rim = ImageChops.subtract(r, b).point(lambda x: max(0, min(255, (x-2)*32)))
    light = body.convert('L')
    shadow, highlight = ((35, 44, 44), (174, 182, 180)) if finish == 'hazel' else ((125, 86, 74), (255, 233, 220))
    metal = ImageOps.colorize(light, shadow, highlight, blackpoint=190, whitepoint=255)
    front = body.convert('RGB')
    if finish == 'hazel':
        glass = ImageOps.colorize(light, (5, 6, 8), (31, 32, 34), blackpoint=212, whitepoint=255)
        # Camera centre and sensor in native layout coordinates.
        mask = Image.new('L',body.size,0)
        draw = ImageDraw.Draw(mask)
        draw.ellipse((1382,37,1416,71),fill=255)
        glass.paste(front,mask=mask)
        draw = ImageDraw.Draw(glass)
        draw.ellipse((1280,44,1301,65),fill=(21,22,24))
        front = glass
    result = Image.composite(metal,front,rim)
    result.putalpha(alpha)
    return result


def framed(raw, finish):
    x,y,w,h = DISPLAY
    if raw.size != (w,h):
        raise ValueError('Expected native Pixel Tablet landscape pixels')
    result = shell(finish).copy()
    with Image.open(ROOT / 'mask.webp') as mask:
        cutout = ImageOps.invert(mask.getchannel('A'))
        result.paste(raw.convert('RGBA'), (x,y), cutout)
    return result


def export(dest):
    entries = {}
    x,y,w,h = DISPLAY
    for finish in FINISHES:
        frame = shell(finish)
        for axis, image, aperture in (
            ('landscape', frame, DISPLAY),
            ('portrait', frame.transpose(Image.Transpose.ROTATE_270), (frame.height-y-h,x,h,w)),
        ):
            target = dest / axis / (finish+'.png')
            target.parent.mkdir(parents=True,exist_ok=True)
            image.save(target, compress_level=4)
            entries[target.relative_to(dest).as_posix()] = dict(canvas=image.size,aperture=aperture,
                sha256=hashlib.sha256(target.read_bytes()).hexdigest())
    for name in ('LICENSE.txt','NOTICE.txt'):
        shutil.copyfile(FRAMES/'pixel-10'/name,dest/name)
    meta = dict(model='Pixel Tablet',specification=REFERENCE,files=entries,
                finishes='Porcelain from Android Studio. Rose and Hazel are illustrative color treatments.')
    (dest/'manifest.json').write_text(json.dumps(meta,indent=2)+'\n')


if __name__ == '__main__':
    export(Path(sys.argv[1]))
