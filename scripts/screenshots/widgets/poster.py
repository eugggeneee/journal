"""Build the two Journal posters from five device captures per theme, no drawn widget content."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import sys

from PIL import Image, ImageDraw, ImageFilter

from pixel_frames import export
from mockups import brand, framed, headline, shape, artwork_palettes

root=Path('gallery')
capture=Path('capture')
frames=root/'frames/pixel-10'


def pixel_phone(screen, finish):
    housing=Image.open(frames/'portrait'/f'{finish}.png').convert('RGBA')
    raw=Image.new('RGBA',housing.size)
    raw.paste(screen,(59,55))
    mask=Image.new('L',housing.size)
    ImageDraw.Draw(mask).rounded_rectangle((56,52,1141,2481),radius=150,fill=255)
    raw.putalpha(mask)
    return Image.alpha_composite(raw,housing)


def poster(mode,beta):
    scheme=artwork_palettes()['default'][mode]
    field,accent,ink=scheme['primaryContainer'],scheme['primary'],scheme['onSurface']
    canvas=Image.new('RGB',(3200,2070),scheme['surface'])
    draw=ImageDraw.Draw(canvas)
    shape(draw,(-10,1380),[(540,1340,704,580,1390,632),(2100,670,2390,1250,3210,852)],
          [(3210,2090),(-10,2090)],field)
    shape(draw,(435,2090),[(991,2090,1020,1500,1734,1550),(2380,1600,2620,1180,3210,1230)],
          [(3210,2090)],accent)
    logo=Path('docs/logo-dark.png' if mode=='dark' else 'docs/logo.png')
    brand(canvas,Image.open(logo).convert('RGBA'),(144,80),ink,field,scheme['onPrimaryContainer'],beta)
    headline(draw,(135,303),'Виджеты',257,ink)
    phones=[('pixel',1,340,1140),('iphone',0,958,1260),('pixel',4,1600,1360),('iphone',2,2242,1260),('pixel',3,2860,1140)]
    for device,page,x,height in phones:
        screen=Image.open(capture/f'{device}-{mode}-{page}.png').convert('RGB')
        phone=(framed(screen,mode) if device=='iphone' else
               pixel_phone(screen, ('indigo','frost')[page==3] if mode=='light' else ('obsidian','lemongrass')[page==3]))
        phone.thumbnail((780,height),Image.Resampling.LANCZOS)
        start=(x-phone.width//2,1290-phone.height//2)
        shadow=Image.new('L',canvas.size)
        shadow.paste(phone.getchannel('A'),(start[0]+13,start[1]+24))
        shadow=shadow.filter(ImageFilter.GaussianBlur(27)).point(lambda a:a//4)
        canvas.paste((18,20,35),(0,0,*canvas.size),shadow)
        canvas.paste(phone,start,phone)
    (root/'mockups').mkdir(exist_ok=True)
    canvas.save(root/'mockups'/('widgets-dark.webp' if mode=='dark' else 'widgets.webp'),quality=96,method=5)


def build():
    export(frames)
    for mode in ('light','dark'):
        for family,size in [('pixel',(1080,2424)),('iphone',(1206,2622))]:
            for n in range(5):
                name=f'{family}-{mode}-{n}.png'
                with Image.open(capture/name) as image:
                    if image.size!=size or image.format!='PNG' or image.convert('L').getextrema()[1]-image.convert('L').getextrema()[0]<60:
                        raise ValueError((name,image.size))
                (root/'raw').mkdir(exist_ok=True)
                shutil.copyfile(capture/name,root/'raw'/name)
        poster(mode,'-beta.' in Path('pubspec.yaml').read_text())
    manifest=dict(ref=os.environ.get('GALLERY_TAG'),commit=os.environ.get('GALLERY_SHA'),source='Native widget gallery hosts, demo data, fixed readings',
                  android='Pixel 10 display profile, Android Emulator 36',ios='iPhone 17, iOS Simulator 26.2',
                  avd=(capture/'avd.txt').read_text().strip(),
                  files={p.relative_to(root).as_posix():hashlib.sha256(p.read_bytes()).hexdigest()
                         for p in sorted(root.rglob('*')) if p.is_file()})
    (root/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')


if __name__=='__main__':
    build()
