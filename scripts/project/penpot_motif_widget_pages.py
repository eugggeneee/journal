"""Editable missing-only widget artwork catalogue for the released beta.27.

Every public, full-color family has all eleven motif choices in the same
left-to-right order, with light/dark rows. The caller has already replayed the
real native matrix and authenticated the base atlas. Existing controls remain
plain, explicit references to that intact atlas; only genuinely missing native
PNGs receive Penpot media/image layers. Never draw or substitute any widget.
"""
from __future__ import annotations

from collections import Counter
import math
from pathlib import Path
import stat
import uuid

from PIL import Image

from penpot_records import ROOT, SHA64, digest, frame, image_shape, label, uid

SOURCE = '074e57efe4dab65a1079990cedcba87e7d3ebc8b'
DEVICES = ('iPhone', 'iPad', 'pixel_6', 'pixel_tablet')
KINDS = ('now', 'schedule', 'tasks', 'grades', 'absences', 'week', 'actions')
THEMES = ('light', 'dark')
MOTIFS = tuple(f'{n:02d}' for n in range(1, 11)) + ('solid',)
MOTIF_NAMES = dict(zip(MOTIFS, ('Классический','Орбита','Лепестки','Прилив','Складка',
                                'Ленты','Расцвет','Облако','Срез','Эхо','Сплошной фон')))
KIND_LABEL = dict(zip(KINDS, ('Сейчас', 'Расписание', 'Задания', 'Отметки', 'Пропуски', 'Неделя', 'Действия')))
DEVICE_LABEL = {'iPhone':'iOS · iPhone', 'iPad':'iOS · iPad',
                'pixel_6':'Android · Pixel 6', 'pixel_tablet':'Android · Pixel Tablet'}
THEME_LABEL = {'light':'Светлая', 'dark':'Тёмная'}
FAMILIES = {'iPhone':('small','medium','large','xlPortrait'),
            'iPad':('small','medium','large','xlPortrait','xlPad'),
            'pixel_6':('2x1','2x2','4x1','4x2','4x4','4x6','tablet'),
            'pixel_tablet':('2x1','2x2','4x1','4x2','4x4','4x6','tablet')}
FAMILY_LABEL = {'small':'Малый', 'medium':'Средний', 'large':'Большой',
                'xlPortrait':'XL · портретный', 'xlPad':'XL · планшетный',
                '2x1':'2 × 1', '2x2':'2 × 2', '4x1':'4 × 1', '4x2':'4 × 2',
                '4x4':'4 × 4', '4x6':'4 × 6', 'tablet':'Планшетный'}
BASE_COUNT = dict(zip(DEVICES, (100,114,142,142)))
NEW_COUNT = dict(zip(DEVICES, (516,656,936,936)))
MARGIN = 48
PANEL_PAD = 24
THEME_WIDTH = 126
CELL_W = 346
CELL_GAP = 16
CELL_PAD = 14
MAX_IMAGE_H = 540
CELL_HEAD = 64
MIN_CELL_H = 254
COLUMN_HEAD = 47
PANEL_HEAD = 78
THEME_GAP = 18
PANEL_WIDTH = 2*PANEL_PAD + THEME_WIDTH + CELL_GAP + len(MOTIFS)*CELL_W + (len(MOTIFS)-1)*CELL_GAP


def require(value, message):
    if not value:
        raise ValueError(message)


def dims(value):
    result = (value.get('width'), value.get('height'))
    require(all(type(v) is int and 0<v<=16384 for v in result), 'Invalid widget original dimensions')
    return result


def valid_uuid(value):
    if not isinstance(value, str):return False
    try:return str(uuid.UUID(value)) == value and value != ROOT
    except (ValueError, AttributeError):return False


def valid_sha(value):
    return isinstance(value, str) and SHA64.fullmatch(value) is not None


def expected_slots():
    """Independently enumerate exactly which original comparisons existed.

    Return original base slots -> their exact prior capture paths, and missing
    slots -> their exact supplemental IDs. No protected family is eligible.
    """
    base, missing = {}, {}
    for device in DEVICES:
        medium = 'medium' if device in ('iPhone','iPad') else '4x2'
        for kind in KINDS:
            for family in FAMILIES[device]:
                for theme in THEMES:
                    for motif in MOTIFS:
                        slot = (device,family,kind,theme,motif)
                        if motif == '01':
                            base[slot] = f'{kind}-{family}-{theme}.png'
                        elif family == medium and kind == 'now':
                            base[slot] = f'now-motif-{motif}.png' if theme == 'dark' else f'now-motif-light-{motif}.png'
                        elif family == medium and motif in ('02','solid'):
                            base[slot] = f'{kind}-motif-{theme}-{motif}.png'
                        else:
                            missing[slot] = f'supp-motif-{kind}-{family}-{theme}-{motif}'
    require(len(base)==498 and len(missing)==3044 and not (base.keys() & missing.keys()), 'Wrong native artwork inventory')
    require(Counter(k[0] for k in base)==BASE_COUNT and Counter(k[0] for k in missing)==NEW_COUNT,
            'Wrong device artwork counts')
    return base, missing


def index_inputs(rows, refs):
    expected_base, expected_new = expected_slots()
    require(isinstance(rows,list) and isinstance(refs,dict) and len(rows)==len(expected_new)
            and set(refs)==set(expected_base), 'Incomplete native/reference widget artwork matrix')
    indexed = {}
    native_paths = set()
    # Base references are authoritative identities from the existing 95-page
    # atlas. Never load these files into this companion's media/objects.
    base_images = set()
    for slot, original in refs.items():
        device,family,kind,theme,motif = slot
        require(isinstance(original,dict) and original.get('profile')==device
                and original.get('path')==expected_base[slot] and valid_sha(original.get('sha256'))
                and all(valid_uuid(original.get(k)) for k in ('pageId','imageId','objectId')),
                'Misbound original base widget reference: '+str(slot))
        dims(original)
        origin_path = (device,original['path']);origin_image=(original['pageId'],original['imageId'])
        require(origin_path not in native_paths and origin_image not in base_images, 'Duplicate original base widget reference')
        native_paths.add(origin_path);base_images.add(origin_image)
    rgba_groups = {}
    for r in rows:
        require(isinstance(r,dict), 'Invalid new widget row')
        slot = tuple(r.get(k) for k in ('profile','family','kind','theme','actualMotif'))
        require(all(isinstance(v,str) for v in slot) and slot in expected_new and slot not in indexed,
                'Missing, duplicate or protected supplemental widget slot: '+str(slot))
        device,family,kind,theme,motif = slot;ident=expected_new[slot]
        expected_renderer='SwiftUI-ImageRenderer' if device in ('iPhone','iPad') else 'RemoteViews-applied'
        settings=r.get('settings')
        require(r.get('id')==ident and r.get('path')==ident+'.png' and r.get('sourceRevision')==SOURCE
                and r.get('fixture')=='showcase' and r.get('minute')==510 and r.get('renderer')==expected_renderer
                and r.get('renderMode')=='full' and r.get('textScale')=='normal' and r.get('locked') is False
                and r.get('supplemental') is False and isinstance(settings,dict)
                and settings.get('color')==theme and settings.get('motif')==motif
                and settings.get('hidePersonal') is False and settings.get('illustration') is True
                and valid_sha(r.get('sha256')) and valid_sha(r.get('rgbaSha256')),
                'Misbound or unauthorized supplemental native artwork: '+ident)
        dims(r)
        target_path = (device,r['path'])
        require(target_path not in native_paths, 'Supplement duplicates original widget path: '+ident)
        native_paths.add(target_path)
        group=slot[:4];seen=rgba_groups.setdefault(group,set())
        require(r['rgbaSha256'] not in seen, 'Duplicate native RGBA choice: '+ident)
        seen.add(r['rgbaSha256']);indexed[slot]=r
    require(set(indexed)==set(expected_new), 'Missing actual native supplemental widget choice')
    return indexed


def image_dimensions(r):
    """Assert the untouched actual PNG matches the verified native receipt."""
    require(isinstance(r.get('file'),(str,Path)), 'Missing actual widget PNG path')
    p=Path(r['file'])
    require(p.is_file() and not p.is_symlink() and stat.S_ISREG(p.lstat().st_mode)
            and digest(p)==r['sha256'], 'Widget PNG changed before artwork page assembly: '+r['path'])
    expected=dims(r)
    with Image.open(p) as png:
        require(png.format=='PNG' and png.size==expected, 'Wrong widget PNG extent: '+r['path'])
        png.verify()
    return p,expected


def image_size(original):
    ow,oh=dims(original)
    scale=min(1.,(CELL_W-2*CELL_PAD)/ow,MAX_IMAGE_H/oh)
    return ow*scale,oh*scale


def counted(n,one,few,many):
    word=many if n%100 in (11,12,13,14) else one if n%10==1 else few if n%10 in (2,3,4) else many
    return f'{n} {word}'


def motif_title(motif):
    return MOTIF_NAMES[motif] if motif=='solid' else f'{motif} · {MOTIF_NAMES[motif]}'


def pages(rows, base_refs, key, stamp):
    """Build 28 platform-device/kind pages with complete 3542 semantic slots.

    Returns pages, shape trees, 3044 new image rows, media, blob mappings.
    Stable semantic IDs, identical order on both platforms, truthful text-only
    placeholders for the 498 base controls, and untouched aspect-bound PNGs.
    """
    require(valid_sha(key) and isinstance(stamp,str) and bool(stamp), 'Wrong artwork catalogue identity')
    found=index_inputs(rows,base_refs)
    result_pages=[];all_shapes={};images=[];media={};objects={};used=set()
    for device in DEVICES:
        for kind_pos,kind in enumerate(KINDS,1):
            pg=uid(key,'widget-motif-page',device,kind)
            name=f'{DEVICE_LABEL[device]} · {kind_pos:02d} {KIND_LABEL[kind]}'
            meta=dict(id=pg,name=name,index=len(result_pages)+1,profile=device,section=kind,sceneCount=0,baseReferenceCount=0)
            result_pages.append(meta)
            shapes={ROOT:frame(ROOT,pg,ROOT,ROOT,'Root Frame',0,0,.01,.01,color='#FFFFFF')}
            all_shapes[pg]=shapes
            def attach(parent,sid,node):
                require(sid not in shapes, 'Duplicate artwork layer ID')
                shapes[sid]=node;shapes[parent]['shapes'].append(sid)
                return sid
            def panel(parent,token,title,x,y,w,h,color,radius=0):
                sid=uid(key,pg,parent,token)
                node=frame(sid,pg,parent,parent,title,x,y,w,h,color=color)
                if radius:node.update({f'r{i}':radius for i in range(1,5)})
                return attach(parent,sid,node)
            def text(parent,token,value,x,y,w,h,size=22,weight=500,color='#26334F'):
                sid=uid(key,pg,parent,token)
                return attach(parent,sid,label(sid,pg,parent,value,x,y,w,h,value,size=size,weight=weight,color=color))

            section_slots=[(device,family,kind,theme,motif) for family in FAMILIES[device] for theme in THEMES for motif in MOTIFS]
            new_count=sum(slot in found for slot in section_slots);ref_count=len(section_slots)-new_count
            cover=panel(ROOT,'header','Вариативность виджетов',MARGIN,MARGIN,PANEL_WIDTH,220,'#263653',24)
            text(cover,'title',name,MARGIN+36,MARGIN+20,PANEL_WIDTH-72,58,40,700,'#FFFFFF')
            summary='Journal 1.1.1-beta.27  ·  '+'  ·  '.join((
                counted(len(FAMILIES[device]),'формат','формата','форматов'),
                counted(len(section_slots),'вариант','варианта','вариантов'),
                counted(new_count,'новый PNG','новых PNG','новых PNG'),
                counted(ref_count,'ссылка на базу','ссылки на базу','ссылок на базу')))
            text(cover,'summary',summary,
                 MARGIN+36,MARGIN+90,PANEL_WIDTH-72,37,26,500,'#E7EDF8')
            mode='SwiftUI ImageRenderer · симулятор' if device in ('iPhone','iPad') else 'RemoteViews · эмулятор Android'
            text(cover,'source',f'{mode} · опубликованный исходник {SOURCE} · тестовые учебные данные, не физическое устройство/лаунчер.',
                 MARGIN+36,MARGIN+135,PANEL_WIDTH-72,34,21,400,'#D6E0F5')
            text(cover,'legend','10 узоров + сплошной фон, две темы. Только обычные полноцветные форматы; защищённые и тонированные поверхности намеренно без узора. Ссылки на базу — не дублированные изображения.',
                 MARGIN+36,MARGIN+177,PANEL_WIDTH-72,30,20,400,'#D6E0F5')
            y=MARGIN+220+32
            for family_pos,family in enumerate(FAMILIES[device],1):
                slots=[(device,family,kind,theme,motif) for theme in THEMES for motif in MOTIFS]
                records=[found[s] if s in found else base_refs[s] for s in slots]
                # Identical comparison cell bounds for all motifs and both
                # themes of this family, even if a different host DPI changes
                # native pixel dimensions. Ratios are never stretched.
                max_h=max(image_size(r)[1] for r in records)
                cell_h=max(MIN_CELL_H,CELL_HEAD+2*CELL_PAD+max_h)
                panel_h=PANEL_HEAD+COLUMN_HEAD+2*cell_h+THEME_GAP+PANEL_PAD
                band=panel(ROOT,'family-'+family,FAMILY_LABEL[family],MARGIN,y,PANEL_WIDTH,panel_h,'#E9EDF5',20)
                n=sum(s in found for s in slots)
                subtitle=counted(n,'новый рендер','новых рендера','новых рендеров')+', '+counted(22-n,'оригинал','оригинала','оригиналов')+' в базовом атласе'
                text(band,'title',f'{family_pos:02d} · {FAMILY_LABEL[family]}  ·  {subtitle}',
                     MARGIN+PANEL_PAD,y+18,PANEL_WIDTH-2*PANEL_PAD,42,29,700)
                start_x=MARGIN+PANEL_PAD+THEME_WIDTH+CELL_GAP
                for mi,motif in enumerate(MOTIFS):
                    x=start_x+mi*(CELL_W+CELL_GAP)
                    text(band,'column-'+motif,motif_title(motif),x+CELL_PAD,y+PANEL_HEAD-2,CELL_W-2*CELL_PAD,COLUMN_HEAD-5,21,700,'#35486D')
                for ti,theme in enumerate(THEMES):
                    ty=y+PANEL_HEAD+COLUMN_HEAD+ti*(cell_h+THEME_GAP)
                    dark=theme=='dark'
                    ink='#F4F6FC' if dark else '#23324A'
                    muted='#C1CCE2' if dark else '#53617B'
                    bg='#222B39' if dark else '#FAFBFE'
                    base_bg='#344359' if dark else '#DFE7F5'
                    # Visible theme row heading independent of the PNGs.
                    theme_header=panel(band,'theme-'+theme,THEME_LABEL[theme],MARGIN+PANEL_PAD,ty,THEME_WIDTH,cell_h,
                                       '#34435B' if dark else '#F4F6FD',12)
                    text(theme_header,'label',THEME_LABEL[theme],MARGIN+PANEL_PAD+10,ty+18,THEME_WIDTH-20,34,19,700,ink)
                    for mi,motif in enumerate(MOTIFS):
                        slot=(device,family,kind,theme,motif)
                        require(slot not in used,'Duplicate semantic widget artwork slot');used.add(slot)
                        x=start_x+mi*(CELL_W+CELL_GAP)
                        token=f'slot-{theme}-{motif}'
                        if slot in base_refs:
                            ref=base_refs[slot]
                            tile=panel(band,token,f'В базовом атласе · {ref["path"]}',x,ty,CELL_W,cell_h,base_bg,12)
                            text(tile,'base-label','В базовом атласе',x+CELL_PAD,ty+12,CELL_W-2*CELL_PAD,31,20,700,ink)
                            text(tile,'base-path',ref['path'],x+CELL_PAD,ty+49,CELL_W-2*CELL_PAD,55,17,500,ink)
                            text(tile,'base-dims',f'{ref["width"]} × {ref["height"]} px · существующий кадр',x+CELL_PAD,ty+105,CELL_W-2*CELL_PAD,27,15,400,muted)
                            text(tile,'base-page-label','Страница базы',x+CELL_PAD,ty+141,CELL_W-2*CELL_PAD,23,14,500,muted)
                            text(tile,'base-page-id',ref['pageId'],x+CELL_PAD,ty+165,CELL_W-2*CELL_PAD,25,14,500,ink)
                            text(tile,'base-image-label','Кадр базы',x+CELL_PAD,ty+194,CELL_W-2*CELL_PAD,23,14,500,muted)
                            text(tile,'base-image-id',ref['imageId'],x+CELL_PAD,ty+218,CELL_W-2*CELL_PAD,25,14,500,ink)
                            meta['baseReferenceCount']+=1
                            continue
                        r=found[slot];path,dimension=image_dimensions(r);iw,ih=image_size(r)
                        tile=panel(band,token,r['id'],x,ty,CELL_W,cell_h,bg,12)
                        text(tile,'status','Нативный рендер',x+CELL_PAD,ty+12,CELL_W-2*CELL_PAD,27,18,700,ink)
                        text(tile,'size',f'{dimension[0]} × {dimension[1]} px',x+CELL_PAD,ty+41,CELL_W-2*CELL_PAD,22,16,400,muted)
                        # Aspect lock + unmodified source bytes. Never scale up.
                        ix=x+(CELL_W-iw)/2;iy=ty+CELL_HEAD+(cell_h-CELL_HEAD-ih)/2
                        require(math.isclose(iw/ih,dimension[0]/dimension[1],rel_tol=1e-12) and
                                iw<=dimension[0] and ih<=dimension[1], 'Native image aspect or scale changed')
                        image_id=uid(key,pg,'image',device,r['path']);mid=uid(key,'media','widget',device,r['path']);oid=uid(key,'object',r['sha256'])
                        require(mid not in media,'Duplicate supplemental widget media')
                        image_name=f'beta27-variations-{device}-{r["path"]}'
                        attach(tile,image_id,image_shape(image_id,pg,tile,image_name,ix,iy,iw,ih,mid,dimension))
                        media[mid]=dict(id=mid,width=dimension[0],height=dimension[1],name=image_name,mtype='image/png',mediaId=oid,isLocal=True,createdAt=stamp)
                        if oid in objects:require(objects[oid][1]==r['sha256'],'Supplemental object ID collision')
                        objects.setdefault(oid,(path,r['sha256']))
                        images.append({k:v for k,v in r.items() if k!='file'}|dict(section=KIND_LABEL[kind],scene=r['id'],pageId=pg,
                                      frameId=tile,imageId=image_id,mediaId=mid,objectId=oid,x=ix,y=iy,frameWidth=iw,frameHeight=ih))
                        meta['sceneCount']+=1
                y+=panel_h+26
            require(meta['sceneCount']==new_count and meta['baseReferenceCount']==ref_count,'Incomplete widget artwork page')
    require(len(result_pages)==28 and used==set(found)|set(base_refs) and not (set(found)&set(base_refs)), 'Missing/duplicate artwork semantic page slots')
    require(len(images)==len(rows)==len(media)==3044 and sum(p['baseReferenceCount'] for p in result_pages)==498,
            'Wrong final missing-only widget image/reference counts')
    actual={(r['profile'],r['path'],r['sha256'],r['width'],r['height']) for r in images}
    expected={(r['profile'],r['path'],r['sha256'],r['width'],r['height']) for r in rows}
    require(actual==expected and len(actual)==len(images),'Altered native original inventory')
    return result_pages,all_shapes,images,media,objects
