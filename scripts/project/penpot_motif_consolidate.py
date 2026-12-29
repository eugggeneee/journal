"""One current beta.27 atlas, from exact primary + verified native-only additions.

Run only via penpot_motif_supplement.py's live-plan/raw replay gate. The source
primary remains immutable. No historical raster records are copied. The full
output must fit a single GitHub asset; no lossy conversion or fallback split.
"""
from __future__ import annotations

from collections import Counter
from copy import deepcopy
import hashlib
import json
import math
import struct
from pathlib import Path
import tempfile
import zipfile

from penpot_records import ROOT, STAMP, add_record, digest, inspect_export, uid
from penpot_current_gate import safe_records, page_records, shape_records, verify_shapes, same_geometry
from penpot_motif_companion import serial, app_pages, require
from penpot_motif_widget_pages import pages as widget_pages

MAX_BYTES = 2 * 1024**3
TAG = 'v1.1.1-beta.27'
SOURCE = '074e57efe4dab65a1079990cedcba87e7d3ebc8b'
PRIMARY_SHA = 'e300e68e5ebeedf100cb07050d86fbf0c4966f42fca30128f5dc0a620ed29ae9'
PRIMARY_CAP_SHA = '7c4eaa4a835ad7655d02b9921931db0ee68bd571a55289bce64867796677d037'


def png_proof(stream):
    header=stream.read(24)
    require(len(header)==24 and header[:16]==b'\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR',
            'Original is not a valid PNG IHDR')
    dimensions=struct.unpack('>II',header[16:24])
    require(all(0<v<=16384 for v in dimensions),'Invalid PNG dimensions')
    sha=hashlib.sha256(header)
    while chunk:=stream.read(1024*1024):sha.update(chunk)
    return sha.hexdigest(),dimensions


def check_rows(pages, shapes, images, media, objects):
    declared = {p['id']: p for p in pages}
    require(len(declared) == len(pages) and set(shapes) == set(declared), 'Duplicate/missing pages')
    seen_images, seen_media, seen_shapes, seen_slots = set(), set(), set(), set()
    counts = Counter()
    for pg, group in shapes.items():
        verify_shapes(group, pg)
        ids = set(group) - {ROOT}
        require(not ids & seen_shapes, 'Cross-page shape UUID collision')
        seen_shapes |= ids
    for row in images:
        pg, sid, fid, mid, oid = (row[k] for k in ('pageId','imageId','frameId','mediaId','objectId'))
        slot=(row['profile'],row['path'])
        require(sid not in seen_images and mid not in seen_media and slot not in seen_slots, 'Duplicate raster/media UUID or semantic slot')
        seen_slots.add(slot)
        seen_images.add(sid); seen_media.add(mid); counts[pg] += 1
        shape, parent = shapes[pg][sid], shapes[pg][fid]
        dim = row['width'], row['height']
        require(parent['type'] == 'frame' and shape['type'] == 'rect'
                and shape['parentId'] == shape['frameId'] == fid
                and same_geometry([shape[k] for k in ('x','y','width','height')],
                                  [row[k] for k in ('x','y','frameWidth','frameHeight')])
                and math.isclose(shape['width']/shape['height'], dim[0]/dim[1], rel_tol=1e-9),
                'Native raster shape geometry changed')
        fills = shape['fills']
        require(len(fills) == 1 and 'fillImage' in fills[0], 'Unexpected image fills')
        f = fills[0]['fillImage']; m = media[mid]; o = objects[oid]
        require(f['id'] == mid and f['keepAspectRatio'] is True and (f['width'],f['height']) == dim
                and m['id'] == mid and m['mediaId'] == oid and (m['width'],m['height']) == dim
                and m['mtype'] == 'image/png' and o['sha256'] == row['sha256'] and o['dimensions']==dim, 'Raster binding changed')
    actual = {sid for group in shapes.values() for sid, shape in group.items()
              if any('fillImage' in f for f in shape.get('fills', []))}
    require(actual == seen_images and set(media) == seen_media
            and set(objects) == {r['objectId'] for r in images}, 'Unmanifested/missing native rasters')
    require(all(counts[p['id']] == p['sceneCount'] for p in pages), 'Wrong page native counts')


def primary_layout(z, prefix, cap):
    all_pages = page_records(z, prefix)
    by_id = {p['id']: (n,p) for n,p in all_pages.items()}
    require(len(by_id) == cap['basePages']+cap['newPages'], 'Primary page count differs')
    pages, shapes, media, objects = deepcopy(cap['pages']), {}, {}, {}
    images = deepcopy(cap['images'])
    require(len(pages) == cap['newPages'] and len(images) == cap['nativeImageCount']+cap['widgetImageCount'],
            'Primary current inventory incomplete')
    require(sorted(p['index'] for p in pages) == list(range(len(pages))), 'Wrong primary current page order')
    names = safe_records(z)
    for page in pages:
        n, raw = by_id[page['id']]
        require(all(raw[k] == page[k] for k in ('id','index','name')), 'Primary page declaration mismatch')
        shapes[page['id']], _ = shape_records(z, names, n)
    for row in images:
        mid, oid = row['mediaId'], row['objectId']
        require(mid not in media, 'Duplicate primary media')
        media[mid] = json.loads(z.read(prefix+'media/'+mid+'.json'))
        if oid not in objects:
            png = 'objects/'+oid+'.png'
            obj = json.loads(z.read('objects/'+oid+'.json'))
            size = z.getinfo(png).file_size
            require(obj['id']==oid and obj['contentType']=='image/png' and obj['size']==size,
                    'Primary object metadata differs')
            with z.open(png) as stream:
                sha,dimensions=png_proof(stream)
            objects[oid] = dict(sha256=sha, size=size, member=png,dimensions=dimensions)
    check_rows(pages,shapes,images,media,objects)
    return pages,shapes,images,media,objects


def supplemental_layout(layout):
    pages, shapes, images, media, paths = layout
    objects={}
    for oid,(path,sha) in paths.items():
        require(path.is_file() and not path.is_symlink(), 'Supplemental PNG changed')
        with path.open('rb') as stream: actual,dimensions=png_proof(stream)
        require(actual==sha,'Supplemental PNG changed')
        objects[oid]=dict(sha256=sha,size=path.stat().st_size,path=path,dimensions=dimensions)
    check_rows(pages,shapes,images,media,objects)
    return deepcopy(pages),deepcopy(shapes),deepcopy(images),deepcopy(media),objects


def normalize(groups, base_refs, key):
    pages,shapes,images,media,objects={}, {}, [], {}, {}
    old_object_by_sha={}
    seen_input_objects={}
    primary_refs={}
    for pos,(p,s,rows,m,o) in enumerate(groups):
        require(not set(pages)&{v['id'] for v in p} and not set(media)&set(m), 'Page/media UUID collision')
        for page in p:
            page['index']=len(pages)
            pages[page['id']]=page
        shapes.update(s)
        for old, data in o.items():
            prior=seen_input_objects.setdefault(old,(data['sha256'],data['size']))
            require(prior==(data['sha256'],data['size']), 'Object UUID collision with different bytes')
            oid=uid(key,'canonical-PNG',data['sha256'])
            if oid in objects:
                require((objects[oid]['sha256'],objects[oid]['size'])==(data['sha256'],data['size']),
                        'Canonical UUID/size collision')
            else:
                objects[oid]=data
            old_object_by_sha[(old,data['sha256'])]=oid
        for row in rows:
            old=row['objectId']; new=old_object_by_sha[(old,row['sha256'])]
            if pos==0:
                primary_refs[(row['profile'],row['path'])]={k:row[k] for k in
                    ('profile','path','sha256','width','height','pageId','imageId','objectId')}
            row['objectId']=new
            m[row['mediaId']]['mediaId']=new
            images.append(row)
        media.update(m)
    refs=[]
    for group, values in base_refs.items():
        for slot, old in sorted(values.items()):
            require(primary_refs.get((old['profile'],old['path']))==old, 'Reference does not bind exact current primary')
            current=deepcopy(old)
            current['objectId']=old_object_by_sha[(old['objectId'],old['sha256'])]
            refs.append(dict(group=group,slot=list(slot),original=current,primaryObjectId=old['objectId']))
    result=list(pages.values()),shapes,images,media,objects
    check_rows(*result)
    return result,refs


def write_object(out,z,name,obj):
    info=zipfile.ZipInfo(name,STAMP)
    info.compress_type=zipfile.ZIP_DEFLATED
    info.external_attr=0o100644<<16
    source=z.open(obj['member']) if 'member' in obj else obj['path'].open('rb')
    sha=hashlib.sha256();count=0
    with source as src,out.open(info,'w',force_zip64=True) as dst:
        while chunk:=src.read(1024*1024):
            dst.write(chunk);sha.update(chunk);count+=len(chunk)
    require(sha.hexdigest()==obj['sha256'] and count==obj['size'],'PNG changed while copying')


def verify_output(path, manifest, meta, doc, prefix, layout):
    pages,shapes,rows,media,objects=layout
    require(digest(path)==manifest['outputSHA256'] and path.stat().st_size==manifest['outputBytes']
            and path.stat().st_size<MAX_BYTES,'Consolidated atlas hash/size changed')
    with zipfile.ZipFile(path) as z:
        names=safe_records(z); expected={'manifest.json',prefix.rstrip('/')+'.json'}
        require(json.loads(z.read('manifest.json'))==meta and json.loads(z.read(prefix.rstrip('/')+'.json'))==doc,
                'Document metadata changed')
        actual_pages=page_records(z,prefix)
        require(len(actual_pages)==len(pages),'Missing/extra consolidated pages')
        actual_shapes={}
        for page in pages:
            n=prefix+'pages/'+page['id']+'.json'
            require(actual_pages[n]=={k:page[k] for k in ('id','name','index')},'Consolidated page changed')
            actual_shapes[page['id']], entries=shape_records(z,names,n)
            expected|=entries|{n}
        require(actual_shapes==shapes,'Consolidated shape graph changed')
        actual_media={}
        for mid,obj in media.items():
            n=prefix+'media/'+mid+'.json'; actual_media[mid]=json.loads(z.read(n));expected.add(n)
        require(actual_media==media,'Consolidated media records changed')
        for oid,obj in objects.items():
            png='objects/'+oid+'.png';record='objects/'+oid+'.json'
            require(json.loads(z.read(record))==dict(id=oid,bucket='file-media-object',contentType='image/png',size=obj['size']),
                    'Consolidated object metadata changed')
            with z.open(png) as f:
                require(png_proof(f)==(obj['sha256'],obj['dimensions']) and z.getinfo(png).file_size==obj['size'],
                        'Consolidated PNG SHA/CRC/size differs')
            expected|={png,record}
        require(expected==names,'Unexpected record, possibly historical payload')
        check_rows(pages,actual_shapes,rows,actual_media,objects)
    return manifest


def assemble(primary,cap,base,identity,layouts,refs,receipts,out,*,limit=MAX_BYTES):
    require(not out.exists() and out.parent.is_dir(),'Output must be new')
    require(digest(primary)==base['archiveSha256'] and primary.stat().st_size==base['archiveBytes'],
            'Primary bytes changed')
    key=hashlib.sha256(serial({'base':base,'identity':identity,'kind':'single-current'})).hexdigest()
    meta,doc,oldprefix,_,_=inspect_export(primary,base['archiveSha256'])
    require(meta.get('relations',[])==[] and doc.get('isShared',False) is False,'Linked libraries unsupported')
    meta,doc=deepcopy(meta),deepcopy(doc)
    file_id=uid(key,'single-current'); title='Journal · 1.1.1-beta.27 · Актуальный интерфейс и вариативность'
    meta['files'][0].update(id=file_id,name=title);doc.update(id=file_id,name=title)
    prefix='files/'+file_id+'/'
    with tempfile.TemporaryDirectory(prefix='single-current-penpot-',dir=out.parent) as tmp, zipfile.ZipFile(primary) as z:
        stage=Path(tmp)/'out';stage.mkdir()
        layout, references=normalize([primary_layout(z,oldprefix,cap)]+[supplemental_layout(v) for v in layouts],refs,key)
        pages,shapes,images,media,objects=layout
        require(len(images)==len(cap['images'])+sum(len(v[2]) for v in layouts)
                and len(references)==sum(len(v) for v in refs.values()),'Consolidated frame/reference counts differ')
        filename=stage/'current.penpot'
        with zipfile.ZipFile(filename,'x',allowZip64=True) as result:
            add_record(result,'manifest.json',meta);add_record(result,prefix.rstrip('/')+'.json',doc)
            for page in pages:
                n=prefix+'pages/'+page['id']
                add_record(result,n+'.json',{k:page[k] for k in ('id','name','index')})
                for sid,shape in sorted(shapes[page['id']].items()):
                    add_record(result,n+'/'+sid+'.json',shape)
            for mid,obj in sorted(media.items()):
                add_record(result,prefix+'media/'+mid+'.json',obj)
            for oid,obj in sorted(objects.items()):
                add_record(result,'objects/'+oid+'.json',dict(id=oid,bucket='file-media-object',contentType='image/png',size=obj['size']))
                write_object(result,z,'objects/'+oid+'.png',obj)
                require(filename.stat().st_size<limit,'Single atlas exceeds asset cap; previous current remains unchanged')
        require(filename.stat().st_size<limit,'Single atlas exceeds asset cap; previous current remains unchanged')
        manifest=dict(schema='journal-beta27-single-current-v1',identity=identity,base=base,
                      excludedHistoricalPages=cap['basePages'],basePages=0,pages=pages,images=images,
                      primaryImages=len(cap['images']),additionalImages=len(images)-len(cap['images']),
                      baseReferences=references,receipts=receipts,uniqueObjects=len(objects),
                      outputSHA256=digest(filename),outputBytes=filename.stat().st_size)
        verify_output(filename,manifest,meta,doc,prefix,layout)
        (stage/'captures.json').write_text(json.dumps(manifest,ensure_ascii=False,sort_keys=True,indent=2)+'\n')
        stage.rename(out)
    return manifest


def build(primary, captures, base, *, wid_rows,wid_refs,wid_receipts,app_rows,app_refs,app_receipts,catalog,identity,out):
    require(base['archiveSha256']==PRIMARY_SHA and base['capturesSha256']==PRIMARY_CAP_SHA
            and digest(captures)==PRIMARY_CAP_SHA and identity['sourceRevision']==SOURCE,
            'Not the exact verified original beta.27 source')
    cap=json.loads(captures.read_text())
    require(cap['identity']['source']==SOURCE and cap['identity']['tag']==TAG and cap['basePages']==76
            and cap['newPages']==19 and len(cap['images'])==3844,'Wrong exact current primary')
    require((len(wid_rows),len(wid_refs),len(app_rows),len(app_refs))==(3044,498,1864,176),
            'Incomplete exact native additions')
    key=hashlib.sha256(serial({'source':SOURCE,'recipe':identity['captureRun']['recipe'],'base':PRIMARY_SHA,'kind':'single-current'})).hexdigest()
    stamp=identity['publication']['publishedAt']  # reproducible export metadata, not a capture timestamp
    layouts=[widget_pages(wid_rows,wid_refs,uid(key,'widgets'),stamp),
             app_pages(app_rows,app_refs,catalog,uid(key,'app'),stamp)]
    return assemble(primary,cap,base,identity,layouts,{'widgets':wid_refs,'app':app_refs},
                    {'widgets':wid_receipts,'app':app_receipts},out)
