"""Build the Pixel gallery using the same scene names and poster layouts as iOS."""
import json
import os
from pathlib import Path
import sys
import tempfile

from app_capture import DIRS, SIZES, digest, walk, directories
from gallery_spec import MODES, POSTERS, poster_path
from landscape_spec import COMPACT_POSTER, COMPACT_MODE
from pack import names, render_scenes
from source_brand import source_logo

PHONE = ('obsidian', 'frost', 'lemongrass', 'indigo')
TABLET = ('porcelain', 'hazel', 'rose')
FINISH = {'light': 'frost', 'dark': 'obsidian', 'mist-blue': 'indigo',
          'sage': 'lemongrass', 'lavender': 'indigo'}
WIDE = {'pixel': ('home', 'obsidian'), 'tablet': ('schedule', 'hazel')}


def phone_frame(raw, finish):
    from app_frame import pixel_framed
    return pixel_framed(raw, FINISH[finish])


def inventory(scenes, wide):
    result = {f'{mode}/{scene}-{kind}.webp' for scene in scenes for mode in MODES
              for kind in ('raw','framed-light','framed-dark')}
    result.update(poster_path(name,mode) for mode in MODES for name in POSTERS)
    for model, finishes in [('pixel-10', PHONE), ('pixel-tablet', TABLET)]:
        result.update(f'frames/{model}/{axis}/{finish}.png'
                      for axis in ('portrait','landscape') for finish in finishes)
        result.update(f'frames/{model}/{file}' for file in ('manifest.json','LICENSE.txt','NOTICE.txt'))
    if wide:
        result.add(COMPACT_POSTER)
    return result | {'README.md'}


def metadata(app,tag,source,channel,wide,originals):
    scenes = names(json.loads((app/'assets/icons/icons.json').read_text()))
    profiles = ['android', *WIDE] if wide else ['android']
    return dict(tag=tag,commit=source,channel=channel,scenes=scenes,
                captures={p:digest(originals/DIRS[p]/'capture.json') for p in profiles})


def validate(root,app,tag,source,channel,wide,originals):
    # No image decoder on the write-enabled runner.
    meta = metadata(app,tag,source,channel,wide,originals)
    expected = inventory(meta['scenes'],wide)
    if walk(root) != expected | {'manifest.json'}:
        raise ValueError('Incomplete Pixel gallery or unexpected paths')
    directories(root, expected)
    meta['files'] = {name:digest(root/name) for name in expected}
    if meta != json.loads((root/'manifest.json').read_text()):
        raise ValueError('Pixel gallery is for another release or the files changed')


def build(originals, output, app):
    from PIL import Image
    import pixel_frames
    import pixel_tablet
    from app_frame import pixel_mask, render
    from landscape import poster
    from mockups import posters

    tag,source,channel = (os.environ[k] for k in ('TAG','SOURCE_SHA','GALLERY_CHANNEL'))
    wide = os.environ['LANDSCAPE']=='true'
    meta = metadata(app,tag,source,channel,wide,originals)
    logo = source_logo(app)
    pixel_mask()
    # Restrict the public pack to the same 65 scenes as iOS. The full catalog stays sealed.
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        staging = Path(temp)
        for mode in MODES:
            (staging/mode).mkdir()
            for scene in meta['scenes']:
                rel = f'{mode}/{scene}.png'
                os.link(originals/DIRS['android']/rel,staging/rel)
        render_scenes(staging, output/'android', meta['scenes'], SIZES['android'], phone_frame)
    posters(output,logo,channel)
    for mode in MODES:
        (output/'android'/mode).rename(output/mode)
    (output/'android').rmdir()
    pixel_frames.export(output/'frames/pixel-10')
    pixel_tablet.export(output/'frames/pixel-tablet')
    if wide:
        layers = {}
        for profile,(scene,finish) in WIDE.items():
            path = originals/DIRS[profile]/COMPACT_MODE/(scene+'.png')
            with Image.open(path) as image:
                layers['iphone' if profile=='pixel' else 'ipad'] = render(image.convert('RGB'), profile, finish)
        poster(output,logo,COMPACT_MODE,channel,layers=layers,destination=COMPACT_POSTER)
    (output/'README.md').write_text(f'# Journal {tag} · Android\n\n'
        '[Светлая тема](light/) · [Тёмная тема](dark/) · [Макеты](mockups/)\n\n'
        '[Pixel 10](frames/pixel-10/) · [Pixel Tablet](frames/pixel-tablet/)\n\n'
        'Размеры рамок соответствуют Android Studio. Оттенки корпусов смоделированы.\n')
    meta['files'] = {name:digest(output/name) for name in sorted(inventory(meta['scenes'],wide))}
    (output/'manifest.json').write_text(json.dumps(meta,indent=2)+'\n')
    validate(output,app,tag,source,channel,wide,originals)


if __name__ == '__main__':
    build(*(Path(arg) for arg in sys.argv[1:]))
