"""In-memory current beta.27 motif page layout; no independently written companion files."""
from __future__ import annotations

from collections import Counter, defaultdict
import json

from penpot_records import ROOT, digest, frame, image_shape, label, uid

TAG='v1.1.1-beta.27'
MODES=('light','dark')
PROFILES=('portrait','android')
THEME_LABEL={'light':'Светлая','dark':'Тёмная'}
PROFILE_LABEL={'portrait':'iOS · iPhone','android':'Android · Pixel 10'}
FOLD_LABEL={'expanded':'Раскрыта','collapsed':'Свёрнута'}


def require(ok,message):
    if not ok:raise ValueError(message)


def serial(value):
    return json.dumps(value,ensure_ascii=False,sort_keys=True,separators=(',',':'),allow_nan=False).encode()


def add_shape(shapes,parent,sid,shape):
    require(sid not in shapes,'Duplicate companion shape identity')
    shapes[sid]=shape
    shapes[parent]['shapes'].append(sid)


def app_pages(rows,refs,catalog,key,stamp):
    """One state per page, ten art bands and matching OS/theme/fold cells."""
    found={(r['profile'],r['scene'],r['theme']):r for r in rows}
    require(len(found)==len(rows),'Duplicate actual app original')
    by_state=defaultdict(list)
    for r in catalog:by_state[r['state']].append(r)
    pages=[];all_shapes={};images=[];media={};objects={};used=set()
    for index,(state,states) in enumerate(by_state.items(),1):
        pg=uid(key,'app-page',state);name='beta.27 · '+states[0]['caption']
        pages.append(dict(id=pg,name=name,index=index,profile='app',section=state,sceneCount=0))
        shapes={ROOT:frame(ROOT,pg,ROOT,ROOT,'Root Frame',0,0,.01,.01,color='#FFFFFF')};all_shapes[pg]=shapes
        folds=tuple(f for f in ('expanded','collapsed') if any(r['fold']==f for r in states))
        cell_w=326; cell_h=770; columns=len(folds)*len(MODES); gap=18; margin=48; band_w=columns*cell_w+(columns-1)*gap+40
        header=uid(key,pg,'header');add_shape(shapes,ROOT,header,frame(header,pg,ROOT,ROOT,'Проверенный интерфейс',margin,margin,band_w,278))
        def text(parent,token,value,x,y,w,h,size=22,weight=500,color='#26334F'):
            sid=uid(key,pg,parent,token);add_shape(shapes,parent,sid,label(sid,pg,parent,value,x,y,w,h,value,size=size,weight=weight,color=color))
        text(header,'title',name,margin+20,margin+18,band_w-40,84,34,700)
        text(header,'fixture',states[0]['fixture'],margin+20,margin+110,band_w-40,88,20)
        text(header,'provenance','Точные нативные PNG; подписи «В базовом атласе» ссылаются на оригиналы, не заменяют их.',margin+20,margin+204,band_w-40,58,19)
        state_rows={(r['motif'],r['fold']):r for r in states}
        require(len(state_rows)==len(states),'Duplicate semantic app state')
        y=margin+298
        for motif in range(1,11):
            band=uid(key,pg,'motif',str(motif));h=76+len(PROFILES)*(cell_h+gap)+20
            add_shape(shapes,ROOT,band,frame(band,pg,ROOT,ROOT,f'Узор {motif:02d}',margin,y,band_w,h))
            text(band,'motif',f'Узор {motif:02d}',margin+20,y+16,band_w-40,44,28,700)
            for i,profile in enumerate(PROFILES):
                top=y+76+i*(cell_h+gap)
                for j,(fold,theme) in enumerate((f,t) for f in folds for t in MODES):
                    semantic=state_rows[(motif,fold)];k=(profile,semantic['scene'],theme)
                    x=margin+20+j*(cell_w+gap);tile=uid(key,pg,semantic['scene'],profile,theme)
                    dark=theme=='dark';bg='#212631' if dark else '#FFFFFF';ink='#F3F4FC' if dark else '#26334F'
                    add_shape(shapes,band,tile,frame(tile,pg,band,band,f'{PROFILE_LABEL[profile]} · {FOLD_LABEL[fold]} · {THEME_LABEL[theme]}',x,top,cell_w,cell_h,color=bg))
                    text(tile,'title',PROFILE_LABEL[profile],x+12,top+12,cell_w-24,28,22,700,ink)
                    text(tile,'mode',f'{FOLD_LABEL[fold]} · {THEME_LABEL[theme]}',x+12,top+44,cell_w-24,28,19,500,ink)
                    require(k not in used,'Duplicate semantic app slot');used.add(k)
                    if k in refs:
                        require(k not in found,'Original reference duplicated as new raster')
                        ref=refs[k]
                        text(tile,'base','В базовом атласе',x+12,top+120,cell_w-24,40,22,700,ink)
                        text(tile,'name',ref['path'],x+12,top+190,cell_w-24,110,16,500,ink)
                        if ref.get('pageId'):
                            text(tile,'page','Страница '+ref['pageId'],x+12,top+315,cell_w-24,92,16,500,ink)
                        continue
                    r=found.get(k);require(r is not None,'Missing actual supplementary app original')
                    iw=min(cell_w-24,(cell_h-122)*r['width']/r['height']);ih=iw*r['height']/r['width'];ix=x+(cell_w-iw)/2;iy=top+82
                    image_id=uid(key,pg,'image',r['profile'],r['path']);mid=uid(key,'media','app',r['profile'],r['path']);oid=uid(key,'object',r['sha256'])
                    require(mid not in media and digest(r['file'])==r['sha256'],'Changed or duplicate app PNG')
                    add_shape(shapes,tile,image_id,image_shape(image_id,pg,tile,r['path'],ix,iy,iw,ih,mid,(r['width'],r['height'])))
                    media[mid]=dict(id=mid,width=r['width'],height=r['height'],name=r['path'],mtype='image/png',mediaId=oid,isLocal=True,createdAt=stamp)
                    if oid in objects:require(objects[oid][1]==r['sha256'],'Object collision')
                    objects.setdefault(oid,(r['file'],r['sha256']))
                    images.append({k:v for k,v in r.items() if k!='file'}|dict(pageId=pg,frameId=tile,imageId=image_id,mediaId=mid,objectId=oid,x=ix,y=iy,frameWidth=iw,frameHeight=ih))
                    pages[-1]['sceneCount']+=1
            y+=h+24
    require(used==set(found)|set(refs) and not (set(found)&set(refs)) and len(images)==len(rows),'Incomplete actual/reference app slots')
    return pages,all_shapes,images,media,objects
