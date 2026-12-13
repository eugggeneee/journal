"""Use the official Pixel 10 aperture and preserve the original camera, buttons and glass."""
import hashlib
import json
from pathlib import Path
import shutil
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from frame_finishes import recolor
from gallery_spec import FRAMES

ROOT = FRAMES / 'pixel-10'
FINISHES = {
    'indigo': ((71, 95, 188), (182, 199, 255)),
    'frost': ((164, 183, 199), (237, 247, 253)),
    'lemongrass': ((168, 174, 114), (238, 241, 183)),
    'obsidian': ((58, 60, 67), (144, 148, 157)),
}
DISPLAY = (59,55,1080,2424)


def render():
    with Image.open(ROOT/'indigo.webp') as original:
        source = original.convert('RGBA')
    if source.size != (1205,2535):
        raise ValueError(source.size)
    r,g,b,alpha = source.split()
    # Select only the blue anodized rim. Leave the lens and glass at exactly their original alpha.
    metal = ImageChops.subtract(b,r).point(lambda n: min(255,max(0,(n-8)*14)))
    clear = ImageDraw.Draw(metal)
    clear.rectangle((220,52,978,2474),fill=0)
    metal = metal.filter(ImageFilter.MaxFilter(3))
    # Studio light across the shoulder, a darker middle and narrow reflected strips.
    light = Image.new('L',(1,source.height))
    import math
    for y in range(source.height):
        level = 116 + 63*math.exp(-((y-235)/245)**2) + 35*math.exp(-((y-2125)/390)**2)
        light.putpixel((0,y),round(level))
    gray = ImageChops.add(source.convert('L'),light.resize(source.size),offset=-113)
    gray = ImageOps.autocontrast(gray,cutoff=0)
    bevel = Image.new('L',source.size)
    pen = ImageDraw.Draw(bevel)
    for inset,level in [(3,48),(4,84),(5,47),(8,20),(9,18),(14,24)]:
        pen.rounded_rectangle((inset,inset,1197-inset,2530-inset),202-inset,outline=level)
    gray = ImageChops.add(gray,bevel.filter(ImageFilter.GaussianBlur(1.2)))
    base = Image.merge('RGBA',(gray,gray,gray,alpha))
    for name,tone in FINISHES.items():
        tinted = recolor(base,Image.new('L',base.size,255),tone)
        frame = Image.composite(tinted,source,metal)
        if frame.getchannel('A').tobytes()!=alpha.tobytes() or frame.getpixel((600,1000))[3]:
            raise ValueError('Invalid cutout')
        yield name,frame


def export(dest):
    files={}
    for name,frame in render():
        for axis in ['portrait','landscape']:
            target=dest/axis/(name+'.png')
            target.parent.mkdir(parents=True,exist_ok=True)
            image=frame if axis=='portrait' else frame.transpose(Image.Transpose.ROTATE_90)
            image.save(target,optimize=True)
            files[target.relative_to(dest).as_posix()]=hashlib.sha256(target.read_bytes()).hexdigest()
    for name in ['LICENSE.txt','NOTICE.txt']:
        shutil.copyfile(ROOT/name,dest/name)
    meta=dict(model='Google Pixel 10',screenXYWH=DISPLAY,landscapeXYWH=(55,66,2424,1080),
              body=(1205,2535),finishes=list(FINISHES),sha256=files)
    (dest/'manifest.json').write_text(json.dumps(meta,indent=2)+'\n')


if __name__=='__main__':
    export(Path(sys.argv[1]))
