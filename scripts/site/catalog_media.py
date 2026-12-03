"""PNG-карточки AltStore и совместимые адреса опубликованного источника."""
import hashlib
import shutil
import subprocess

from PIL import Image
from material import BASE, ORIGIN


def attach(output, release, gallery, source):
    tag = release['tag']
    app = source['apps'][0]
    binary = subprocess.check_output(['git','show',tag+':docs/logo.png'])
    icon_dir = output/'ios'/'media'/tag
    icon_dir.mkdir(exist_ok=True, parents=True)
    (icon_dir/'icon.png').write_bytes(binary)
    app['iconURL'] = source['iconURL'] = ORIGIN + BASE + f'ios/media/{tag}/icon.png'
    if release['channel'] == 'stable':
        (output/'ios/icon.png').write_bytes(binary)
    if not gallery or gallery.tag != tag:
        source.pop('headerURL',None)
        return
    stamp = hashlib.sha256((gallery.root/'manifest.json').read_bytes()).hexdigest()[:12]
    destination = output/'ios'/'media'/f'{tag}-{stamp}'
    destination.mkdir(parents=True,exist_ok=True)
    base = ORIGIN + BASE + destination.relative_to(output).as_posix() + '/'
    (destination/'icon.png').write_bytes(binary)
    cards = []
    for mode in ('light','dark'):
        name = 'overview' if mode == 'light' else 'overview-dark'
        url = gallery.image('mockups/'+name+'.webp',1000)
        with Image.open(output/url.removeprefix(BASE)) as frame:
            frame.convert('RGB').save(destination/f'header-{mode}.jpg',quality=90)
        if release['channel'] == 'stable':
            alias = 'header.jpg' if mode == 'light' else 'header-dark.jpg'
            shutil.copyfile(destination/f'header-{mode}.jpg',destination.parent/alias)
    for scene in ('home-default','schedule','grades','absences','tasks'):
        for mode in ('light','dark'):
            url = gallery.screen(scene,mode,810)
            name = f'{scene}-framed-{mode}.png'
            with Image.open(output/url.removeprefix(BASE)) as frame:
                frame.save(destination/name)
                cards.append(dict(imageURL=base+name,width=frame.width,height=frame.height))
    source['headerURL'] = base + 'header-light.jpg'
    app['screenshots'] = cards
    app['screenshotURLs'] = [x['imageURL'] for x in cards]
