"""Append current Dart-rendered Journal evidence to its checked Penpot atlas.

Usage: python update_penpot.py BASE.penpot PNG_DIRECTORY OUTPUT.penpot
No screenshots are synthesized. Existing pages and prototype links retain IDs.
"""
import copy
import hashlib
import io
import json
from pathlib import Path
import re
import sys
import uuid
import zipfile

from PIL import Image

BASE_SHA = '0eb25fcc24d70623bb892b744ce1940746fdcfa26012d9a6f8d527d4df147509'
VERSION = '1.1.1-beta.20'
ZERO = '00000000-0000-0000-0000-000000000000'
TEMPLATE = '207e98fc-ea25-5d0f-926a-b9fd578706e2'
STAMP = (2026, 12, 22, 4, 44, 0)
DATE = '2026-12-22T04:44:00Z'


def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def encode(d):
    return json.dumps(d, ensure_ascii=False, separators=(',', ':')).encode('utf-8')


def make(base, captures, dest):
    if digest(base) != BASE_SHA:
        raise ValueError('Неверный исходный экспорт beta.19')
    images = {}
    groups = [('iOS', 'light'), ('iOS', 'dark'), ('android', 'light'), ('android', 'dark')]
    for f in captures.glob('*.png'):
        m = re.fullmatch(r'(iOS|android)-(dark|light)-(\d\d)-(.+)', f.stem)
        if not m:
            raise ValueError(f'Некорректное имя кадра: {f.name}')
        system, theme, number, name = m.groups()
        group = images.setdefault((number, name), {})
        group[system, theme] = f
    if len(images)!=36 or {int(n) for n,_ in images}!=set(range(1,37)) or any(set(g) != set(groups) for g in images.values()):
        raise ValueError('Каждая сцена требует обе темы для обоих профилей')
    print(f'{len(images)} scenes × 4 profiles', flush=True)
    with zipfile.ZipFile(base) as z:
        def read(name):
            return json.loads(z.read(name))
        manifest = read('manifest.json')
        file = manifest['files'][0]
        fid = file['id']
        r = f'files/{fid}/'
        src = r + f'pages/{TEMPLATE}/'

        def uid(key):
            return str(uuid.uuid5(uuid.UUID(fid), VERSION + '/' + key))

        def get(key):
            return read(src + key + '.json')

        labels={40: 'Главная, отметки, семестр и .journal', 41: 'Настройки и предпочтения', 42: 'Расписание, записи и задания'}
        def location(n):
            return (40,17) if n==36 else (40,n) if n<=16 else ((41,n-16) if n<=25 else (42,n-25))
        def pageid(idx):
            return uid('page' if idx==40 else 'page/'+str(idx))
        roots={}
        for idx in labels:
            x=get(ZERO);x.update(pageId=pageid(idx),shapes=[]);roots[idx]=x
        updated,added={},{}
        frame = get('9aa3eb21-c8a4-51bb-8afd-6fb732a7581d')
        tagstyle = get('bb86919c-cdab-5c9f-b5be-5321e651552f')
        titlestyle = get('8fa2f3ba-6f98-527f-8c24-f9da8666b0fc')
        imgstyle = get('12c741a8-14b9-5ff6-9fc3-e3cc6ea8ca5e')

        def shape(template, key, name, parent, x, y, w, h):
            d = copy.deepcopy(template)
            d.update(id=key, name=name, pageId=page, parentId=parent, frameId=parent,
                     x=x, y=y, width=w, height=h, proportion=w/h,
                     selrect=dict(x=x, y=y, x1=x, y1=y, x2=x+w, y2=y+h, width=w, height=h),
                     points=[dict(x=x, y=y), dict(x=x+w, y=y),
                             dict(x=x+w, y=y+h), dict(x=x, y=y+h)])
            d.pop('interactions', None)
            return d

        def save(obj):
            added[directory + obj['id'] + '.json'] = encode(obj)

        def label(template, key, text, parent, x, y, w, h):
            d = shape(template, key, text, parent, x, y, w, h)
            d['content']['children'][0]['children'][0]['children'][0]['text'] = text
            save(d)

        rows = []
        for i, ((number, name), sources) in enumerate(sorted(images.items())):
            idx, local_num=location(int(number))
            page=pageid(idx);directory=r+f'pages/{page}/';root=roots[idx]
            for j, profile in enumerate(groups):
                os, theme = profile
                f = sources[profile]
                raw = f.read_bytes()
                hexdigest = hashlib.sha256(raw).hexdigest()
                with Image.open(io.BytesIO(raw)) as im:
                    assert im.format == 'PNG'
                    w, h = im.size
                    im.verify()
                obj = uid('object/' + hexdigest)
                media = uid('media/' + f.name)
                added[f'objects/{obj}.png'] = raw
                added[f'objects/{obj}.json'] = encode(dict(id=obj, bucket='file-media-object', contentType='image/png', size=len(raw)))
                added[r + f'media/{media}.json'] = encode(dict(id=media, width=w, height=h, name=f.name, mtype='image/png', mediaId=obj, isLocal=True, createdAt=DATE))
                x, y = j*500, (local_num-1)*1020
                caption = name.replace('-', ' ')
                title = f'{idx}.{local_num:02} · {caption}'
                tag = f'Flutter QA · {"iOS" if os=="iOS" else "Android"} · {"светлая" if theme=="light" else "тёмная"}'
                frame_id = uid('frame/' + f.name)
                a, b, c = [uid(k + f.name) for k in ('tag/', 'title/', 'image/')]
                fr = shape(frame, frame_id, f'{title} · {tag}', ZERO, x, y, 460, 980)
                fr['shapes'] = [a, b, c]
                save(fr)
                label(tagstyle, a, tag, frame_id, x+20, y+16, 420, 28)
                label(titlestyle, b, title, frame_id, x+20, y+46, 420, 56)
                iw = min(420, 850*w/h)
                ih = iw*h/w
                s = shape(imgstyle, c, f.name, frame_id, x+(460-iw)/2, y+108, iw, ih)
                s['fills'] = [dict(fillImage=dict(id=media, width=w, height=h, name=f.name, mtype='image/png', keepAspectRatio=True))]
                save(s)
                root['shapes'].append(frame_id)
                rows.append((directory,frame_id, media, obj, w, h, hexdigest))
        for idx,page_label in labels.items():
            page=pageid(idx);directory=r+f'pages/{page}/'
            save(roots[idx])
            added[r+'pages/'+page+'.json']=encode(dict(id=page,index=idx,name=f'{idx}  {page_label} · Flutter QA · {VERSION}'))
        file['name'] = 'Journal · '+VERSION+' · Главная, отметки и данные'
        updated['manifest.json'] = encode(manifest)
        meta = r[:-1]+'.json'
        updated[meta] = encode(dict(read(meta), name=file['name']))
        # Preserve prototype destinations on the original pages, but identify
        # out-of-date visual evidence explicitly rather than passing it off as current.
        for n in z.namelist():
            if n.startswith(r+'pages/') and n.count('/') == 3:
                d = read(n)
                if d.get('index') in set(range(5, 23)) | {24, 25, 26, 27, 39} and 'Архив' not in d['name']:
                    d['name'] += ' · Архив до beta.20'
                    updated[n] = encode(d)

        if set(added) & set(z.namelist()):
            raise ValueError('Объект новой страницы уже существует в исходнике')
        # Preserve compressed records verbatim. Archive hashes must match on the
        # local machine and the Actions runner, even with different zlib builds.
        original = sorted(z.infolist(), key=lambda e:e.header_offset)
        ends = [e.header_offset for e in original[1:]] + [z.start_dir]
        with zipfile.ZipFile(dest, 'x') as out, base.open('rb') as source:
            def write(path, data):
                info = zipfile.ZipInfo(path, STAMP)
                info.create_system = 3
                info.external_attr = 0o600 << 16
                out.writestr(info, data, compress_type=zipfile.ZIP_STORED)
            for entry, end in zip(original, ends):
                n = entry.filename
                if n in updated:
                    write(n, updated[n])
                else:
                    source.seek(entry.header_offset)
                    size = end-entry.header_offset
                    cloned = copy.copy(entry)
                    cloned.header_offset = out.fp.tell()
                    data = source.read(size)
                    assert len(data) == size
                    out.fp.write(data)
                    out.filelist.append(cloned)
                    out.NameToInfo[n] = cloned
                    out.start_dir = out.fp.tell()
            for n, data in sorted(added.items()):
                write(n, data)
        with zipfile.ZipFile(dest) as out:
            assert out.testzip() is None
            assert len(out.namelist()) == len(set(out.namelist())) == len(original)+len(added)
            assert all(z.getinfo(n).CRC == out.getinfo(n).CRC for n in z.namelist() if n not in updated)
            assert sum(len(root['shapes']) for root in roots.values())==len(rows)
            assert json.loads(out.read(meta))['name'] == manifest['files'][0]['name']
            for directory, frame_id, media, obj, w, h, sha in rows:
                frame = json.loads(out.read(directory+frame_id+'.json'))
                children = [json.loads(out.read(directory+i+'.json')) for i in frame['shapes']]
                assert all(c['parentId'] == frame_id and c['frameId'] == frame_id for c in children)
                ref = children[-1]['fills'][0]['fillImage']
                assert (ref['id'], ref['width'], ref['height']) == (media, w, h)
                assert json.loads(out.read(r+'media/'+media+'.json'))['mediaId'] == obj
                assert hashlib.sha256(out.read('objects/'+obj+'.png')).hexdigest() == sha
        print(f'{len(rows)} exact PNG frames; {len(original)} existing entries preserved; 43 pages\n{dest.stat().st_size} bytes · SHA-256 {digest(dest)}')


if __name__ == '__main__':
    make(*(Path(v) for v in sys.argv[1:]))
