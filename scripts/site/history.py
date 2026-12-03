"""Подобрать для тега последний подлинный архивный кадр по истории манифестов."""
import hashlib
import json
import subprocess
from io import BytesIO

from PIL import Image
from material import BASE, REPO


def history(checkout, items, output, galleries):
    def git(*args, optional=False):
        proc = subprocess.run(['git','-C',str(checkout),*args],capture_output=True)
        if optional and proc.returncode:
            return b''
        proc.check_returncode()
        return proc.stdout

    wanted = {item['tag'] for item in items} - {g.tag for g in galleries.values()}
    found = {}
    for folder in ('pack/stable','pack/beta','pack'):
        manifest = folder+'/manifest.json'
        for ref in git('log','--format=%H','--',manifest).decode().splitlines():
            raw = git('show',ref+':'+manifest,optional=True)
            if not raw:
                continue
            data = json.loads(raw)
            tag = data['tag']
            if tag not in wanted or tag in found:
                continue
            path = 'mockups/overview.webp'
            if path not in data.get('files',{}):
                continue
            expected = subprocess.check_output(['git','rev-parse',tag+'^{commit}'],text=True).strip()
            if expected != data['commit']:
                raise ValueError('Архивный кадр другого коммита '+tag)
            body = git('show',ref+':'+folder+'/'+path)
            digest = hashlib.sha256(body).hexdigest()
            if digest != data['files'][path]:
                raise ValueError('Повреждён архивный кадр '+tag)
            dest = 'media/archive/'+tag+'-'+digest[:16]+'.webp'
            (output/dest).parent.mkdir(exist_ok=True,parents=True)
            with Image.open(BytesIO(body)) as image:
                image.thumbnail((800,1600),Image.Resampling.LANCZOS)
                image.save(output/dest,quality=85)
            found[tag] = dict(url=BASE+dest,tag=tag,channel=next(i['channel'] for i in items if i['tag']==tag),
                              commit=expected,galleryCommit=ref,path=folder+'/'+path,sha256=digest,
                              source=f'https://raw.githubusercontent.com/{REPO}/{ref}/{folder}/{path}')
    return found
