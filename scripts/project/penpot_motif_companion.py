"""Readable missing-only companion Penpot exports tied to immutable beta.27 base.

Pages/labels are native editable Penpot layers; raster sources are verified
actual app/native widget PNGs, never redrawn. Existing controls are text-only
references to the original 95-page atlas, not duplicate images or mockups.
"""
from __future__ import annotations

from collections import Counter, defaultdict
from copy import deepcopy
from datetime import datetime, timezone
import hashlib
import json
import math
import os
from pathlib import Path
import shutil
import tempfile
import zipfile

from append_beta23 import ROOT, add_record, digest, frame, image_shape, label, safe_base, uid
from penpot_beta25_gate import safe_records,page_records,shape_records,verify_shapes,same_geometry

MAX_BYTES=1_650_000_000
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


def index_page(key,kind,pages,base,identity,count):
    pg=uid(key,'index',kind);meta=dict(id=pg,name='00 · Индекс вариативности',index=0,profile='index',section='index',sceneCount=0)
    shapes={ROOT:frame(ROOT,pg,ROOT,ROOT,'Root Frame',0,0,.01,.01,color='#FFFFFF')}
    h=300+len(pages)*56;panel=uid(key,pg,'panel');add_shape(shapes,ROOT,panel,frame(panel,pg,ROOT,ROOT,'Навигация дополнения',48,48,1800,h))
    def text(token,value,y,size=23,weight=500,height=38):
        sid=uid(key,pg,token);add_shape(shapes,panel,sid,label(sid,pg,panel,value,80,y,1730,height,value,size=size,weight=weight))
    text('title','Journal · beta.27 · Вариативность '+('виджетов' if kind=='widgets' else 'приложения'),75,38,700,54)
    text('source',f'Опубликованный исходник · {identity["sourceRevision"]}',140,22)
    text('base',f'Базовый атлас {base["archiveName"]} · {base["pages"]} страниц сохранены отдельно',185,24,700)
    text('sha','SHA-256 базы: '+base['archiveSha256'],230,18)
    text('count',f'{count} новых подтверждённых нативных PNG. Текстовые ссылки указывают на существующие кадры базы.',268,22)
    for i,p in enumerate(pages):text(str(i),f'{p["index"]:02d} · {p["name"]} · {p["sceneCount"]} новых кадров',330+i*56,22)
    return meta,shapes


def template_metadata(base_archive,base_sha,key,kind):
    meta,document,_,pages,_=safe_base(base_archive,base_sha)
    require(len(pages)==95,'The base must remain the original 95-page atlas')
    require(meta.get('relations',[])==[] and document.get('isShared',False) is False,
            'Companion template must not import unrelated linked libraries')
    meta,document=deepcopy(meta),deepcopy(document)
    file_id=uid(key,'companion-file',kind)
    title='Journal · 1.1.1-beta.27 · Вариативность '+('виджетов' if kind=='widgets' else 'приложения')
    meta['files'][0].update(id=file_id,name=title);document.update(id=file_id,name=title)
    return meta,document,f'files/{file_id}/',f'files/{file_id}.json'


def verify_companion(path,manifest,expected,refs,base_archive,base,identity):
    require(digest(base_archive)==base['archiveSha256'] and base_archive.stat().st_size==base['archiveBytes'],'Base atlas changed during build')
    require(manifest['base']==base and manifest['identity']==identity and manifest['newImages']==len(expected),'Wrong companion identity/count')
    rows=manifest['images'];want={(r['profile'],r['path']):(r['sha256'],r['width'],r['height']) for r in expected}
    actual={(r['profile'],r['path']):(r['sha256'],r['width'],r['height']) for r in rows}
    require(actual==want and len(actual)==len(rows)==len(expected),'Missing/duplicate/altered companion raster inventory')
    require(manifest['baseReferences']==refs,'Changed base-reference inventory')
    with zipfile.ZipFile(path) as z:
        names=safe_records(z);require(z.testzip() is None,'Corrupt companion archive')
        meta=json.loads(z.read('manifest.json'));file_id=meta['files'][0]['id'];prefix=f'files/{file_id}/';docpath=f'files/{file_id}.json'
        require(meta['type']=='penpot/export-files' and meta['version']==1 and len(meta['files'])==1,'Not a Penpot companion export')
        doc=json.loads(z.read(docpath));require(doc['id']==file_id and doc['name']==meta['files'][0]['name'] and doc['features']==meta['files'][0]['features'],'Wrong companion file metadata')
        pages=page_records(z,prefix);declared={p['id']:p for p in manifest['pages']}
        require(len(pages)==len(declared)==len(manifest['pages']) and sorted(p['index'] for p in pages.values())==list(range(len(pages))), 'Wrong companion page indices')
        records={'manifest.json',docpath};shapes={}
        for ppath,page in pages.items():
            pg=page['id'];require(pg in declared and all(declared[pg].get(k)==v for k,v in page.items()),'Wrong companion page metadata')
            value,entries=shape_records(z,names,ppath);verify_shapes(value,pg);shapes[pg]=value;records|=entries|{ppath}
        images_seen=set();media_seen=set();objects={};counts=Counter()
        for r in rows:
            pg,sid,fid,mid,oid=(r[k] for k in ('pageId','imageId','frameId','mediaId','objectId'))
            require(sid not in images_seen and mid not in media_seen,'Duplicate image/media shape');images_seen.add(sid);media_seen.add(mid);counts[pg]+=1
            shape=shapes[pg][sid];parent=shapes[pg][fid];dim=(r['width'],r['height'])
            require(parent['type']=='frame' and shape['type']=='rect' and shape['parentId']==shape['frameId']==fid and same_geometry([shape[k] for k in ('x','y','width','height')],[r[k] for k in ('x','y','frameWidth','frameHeight')]) and math.isclose(shape['width']/shape['height'],dim[0]/dim[1],rel_tol=1e-9),'Wrong native image geometry')
            fill=shape['fills'][0]['fillImage'];mp=prefix+f'media/{mid}.json';op=f'objects/{oid}.json';pp=f'objects/{oid}.png'
            require({mp,op,pp}<=names,'Missing companion media/object')
            media=json.loads(z.read(mp));obj=json.loads(z.read(op))
            require(fill['id']==mid and fill['keepAspectRatio'] is True and (fill['width'],fill['height'])==dim and media['id']==mid and media['mediaId']==oid and (media['width'],media['height'])==dim and obj['id']==oid and obj['contentType']=='image/png' and obj['size']==z.getinfo(pp).file_size,'Wrong media/object binding')
            if oid not in objects:
                with z.open(pp) as f:objects[oid]=hashlib.file_digest(f,'sha256').hexdigest()
            require(objects[oid]==r['sha256'],'Original companion PNG bytes changed')
            records|={mp,op,pp}
        raster_refs={sid for group in shapes.values() for sid,shape in group.items() if any('fillImage' in f for f in shape.get('fills',[]))}
        require(raster_refs==images_seen and records==names and all(counts[pg]==p['sceneCount'] for pg,p in declared.items()),'Unmanifested or missing companion raster/object/page count')
    return len(pages)


def write_companion(base_archive,base,identity,kind,layout,expected,refs,receipts,out,stamp):
    pages,all_shapes,images,media,objects=layout
    key=hashlib.sha256(serial({'source':identity['sourceRevision'],'recipe':identity['captureRun']['recipe'],'base':base['archiveSha256'],'kind':kind})).hexdigest()
    idx,shapes=index_page(key,kind,pages,base,identity,len(expected));pages.insert(0,idx);all_shapes[idx['id']]=shapes
    meta,document,prefix,docpath=template_metadata(base_archive,base['archiveSha256'],key,kind)
    name=f'Journal-1.1.1-beta.27-variations-{kind}';target=out/(name+'.penpot');manifest_path=out/(name+'-captures.json')
    manifest=dict(schema='journal-penpot-motif-companion-v1',kind=kind,identity=identity,base=base,baseReferences=refs,receipts=receipts,pages=pages,images=images,newImages=len(images),uniqueObjects=len(objects))
    require(len(images)==len(expected)==len(media),'Incomplete companion images')
    with zipfile.ZipFile(target,'x',allowZip64=True) as z:
        add_record(z,'manifest.json',meta);add_record(z,docpath,document)
        for page in pages:
            p=prefix+'pages/'+page['id'];meta_page={k:page[k] for k in ('id','name','index')};add_record(z,p+'.json',meta_page)
            for sid,shape in all_shapes[page['id']].items():add_record(z,p+'/'+sid+'.json',shape)
        for mid,value in media.items():add_record(z,prefix+'media/'+mid+'.json',value)
        for oid,(path,sha) in objects.items():
            require(path.is_file() and not path.is_symlink() and digest(path)==sha,'Changed companion original')
            add_record(z,'objects/'+oid+'.json',dict(id=oid,bucket='file-media-object',contentType='image/png',size=path.stat().st_size));add_record(z,'objects/'+oid+'.png',path)
    require(target.stat().st_size<MAX_BYTES,'Companion exceeds safe per-export size; split by page group before publication')
    manifest['outputSha256']=digest(target);manifest['outputBytes']=target.stat().st_size
    verify_companion(target,manifest,expected,refs,base_archive,base,identity)
    manifest_path.write_text(json.dumps(manifest,ensure_ascii=False,sort_keys=True,indent=2)+'\n')
    return dict(name=target.name,sha256=manifest['outputSha256'],bytes=manifest['outputBytes'],captureManifestSha256=digest(manifest_path),pages=len(pages),newImages=len(images),baseReferences=len(refs))


def build_companions(base_archive,base,*,wid_rows,wid_refs,wid_receipts,app_rows,app_refs,app_receipts,catalog,identity,out):
    require(not out.exists() and out.parent.is_dir(),'New companion output required')
    require(len(wid_rows)==3044 and len(wid_refs)==498 and len(app_rows)==1864 and len(app_refs)==176,'Incomplete exact native supplement')
    from penpot_motif_widget_pages import pages as widget_pages
    stamp=datetime.now(timezone.utc).isoformat(timespec='seconds').replace('+00:00','Z')
    def key(kind):return hashlib.sha256(serial({'source':identity['sourceRevision'],'recipe':identity['captureRun']['recipe'],'base':base['archiveSha256'],'kind':kind})).hexdigest()
    with tempfile.TemporaryDirectory(prefix='verified-penpot-companions-',dir=out.parent) as tmp:
        stage=Path(tmp)/'companions';stage.mkdir()
        # Base references are explicit semantic slots, never new duplicate image frames.
        widgetrefs=[dict(slot=list(k),original=v) for k,v in sorted(wid_refs.items())]
        apprefs=[dict(slot=list(k),original=v) for k,v in sorted(app_refs.items())]
        widget_layout=widget_pages(wid_rows,wid_refs,key('widgets'),stamp)
        app_layout=app_pages(app_rows,app_refs,catalog,key('app'),stamp)
        results=[write_companion(base_archive,base,identity,'widgets',widget_layout,wid_rows,widgetrefs,wid_receipts,stage,stamp),
                 write_companion(base_archive,base,identity,'app',app_layout,app_rows,apprefs,app_receipts,stage,stamp)]
        summary=dict(schema='journal-penpot-beta27-variations-release-v1',identity=identity,base=base,companions=results,
                     totalNewNativeImages=sum(r['newImages'] for r in results),totalBaseReferences=sum(r['baseReferences'] for r in results))
        require(summary['totalNewNativeImages']==4908 and summary['totalBaseReferences']==674,'Incomplete final companion coverage')
        (stage/'Journal-1.1.1-beta.27-variations-release.json').write_text(json.dumps(summary,ensure_ascii=False,sort_keys=True,indent=2)+'\n')
        stage.rename(out)
    print(json.dumps(summary,ensure_ascii=False,indent=2));return summary


def verify_companions(base_archive,base,*,wid_rows,wid_refs,wid_receipts,app_rows,app_refs,app_receipts,catalog,identity,out):
    require(out.is_dir() and not out.is_symlink(),'Missing companion outputs')
    summary_path=out/'Journal-1.1.1-beta.27-variations-release.json'
    summary=json.loads(summary_path.read_text())
    require(summary['schema']=='journal-penpot-beta27-variations-release-v1' and summary['identity']==identity and summary['base']==base,'Wrong companion final publication receipt')
    expected=[];total=0;names={summary_path.name}
    for kind,rows,refs,receipts in (('widgets',wid_rows,wid_refs,wid_receipts),('app',app_rows,app_refs,app_receipts)):
        name=f'Journal-1.1.1-beta.27-variations-{kind}'
        target=out/(name+'.penpot');manifest_path=out/(name+'-captures.json');names|={target.name,manifest_path.name}
        require(target.is_file() and not target.is_symlink() and manifest_path.is_file() and not manifest_path.is_symlink(),'Missing safe companion outputs')
        manifest=json.loads(manifest_path.read_text());references=[dict(slot=list(k),original=v) for k,v in sorted(refs.items())]
        require(manifest['kind']==kind and manifest['receipts']==receipts and manifest['outputSha256']==digest(target) and manifest['outputBytes']==target.stat().st_size and 0<target.stat().st_size<MAX_BYTES,'Companion native proof/digest changed')
        count=verify_companion(target,manifest,rows,references,base_archive,base,identity)
        expected.append(dict(name=target.name,sha256=manifest['outputSha256'],bytes=manifest['outputBytes'],captureManifestSha256=digest(manifest_path),pages=count,newImages=len(rows),baseReferences=len(refs)))
        total+=len(rows)
    require(summary['companions']==expected and summary['totalNewNativeImages']==total==4908 and summary['totalBaseReferences']==674 and {p.name for p in out.iterdir()}==names,'Companion final receipt/output set mismatch')
    print(json.dumps(summary,ensure_ascii=False,indent=2));return summary
