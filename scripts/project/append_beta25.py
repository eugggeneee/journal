"""Assemble the exact beta.25 app and widget evidence over the beta.22 archive.

Only the old document title and historical page indices change. All originals
remain raster evidence; page, frame and label objects are editable Penpot layers.
"""
from __future__ import annotations

import argparse
from copy import copy
from datetime import datetime, timezone
import hashlib
import importlib
import json
import math
import os
from pathlib import Path
import shutil
import struct
import sys
import tempfile
import zipfile

from append_beta23 import (
    BASE_SHA, GROUPS, MODES, PLATFORM, PROFILES, ROOT, SHA40, SHA64, THEMES,
    add_record, digest, frame, git_head, group_for, image_shape, label,
    safe_base, uid,
)

TAG = "v1.1.1-beta.25"
SOURCE_SHA = "4dc82aeb8f6093a1ca9723e4e8eeb98a04eed126"
BASE_PAGES = 57
CURRENT_PAGES = 19
WIDGET_DEVICES = ("iPhone", "iPad", "pixel_6", "pixel_tablet")


def verified_inputs(app, recipe_root, root, tag, source, recipe, key, *, expected_tag=None, expected_source=None):
    if tag!=(expected_tag or TAG) or source!=(expected_source or SOURCE_SHA) or not SHA40.fullmatch(source) or not SHA40.fullmatch(recipe) or not SHA64.fullmatch(key):
        raise ValueError(f"Invalid {(expected_tag or TAG).rsplit('-',1)[-1]} exact identity")
    git_head(app,source)
    git_head(recipe_root,recipe)
    recipe_path=(recipe_root/"scripts/screenshots").resolve()
    # app_capture imports app_states lazily while resolving the catalog, so
    # keep the pinned recipe path active for the whole standalone CLI process.
    sys.path.insert(0,str(recipe_path))
    capture=importlib.import_module("app_capture")
    if Path(capture.__file__).resolve()!=recipe_path/"app_capture.py":
        raise ValueError("Native capture verifier was not loaded from the pinned recipe")
    ident=capture.identity(tag,source,recipe,key,"portrait",False)
    summary=capture.complete(root,app,ident,list(PROFILES))
    loaded={}
    receipts={}
    for profile in PROFILES:
        directory=root/capture.DIRS[profile]
        item=json.loads((directory/"capture.json").read_text())
        expected=capture.required(app,profile,False)
        if item.get("sceneCount")!=summary[profile] or set(expected) != {n for n in item["files"] if n.endswith(".png")}:
            raise ValueError(f"Incomplete verified scenes for {profile}")
        dims=capture.SIZES[profile]
        loaded[profile]=(item["device"], dims, {rel:(directory/rel,item["files"][rel]) for rel in sorted(expected)})
        receipts[profile]={"captureSHA256":digest(directory/"capture.json"),
                           "proofSHA256":digest(directory/"proof.json"),
                           "deviceSHA256":digest(directory/"device.json"),
                           "sceneCount":summary[profile],"directory":capture.DIRS[profile]}
    return loaded,receipts


def append(base: Path, output: Path, manifest_output: Path, captures, receipts,
           identity: dict, *, widget_rows, widget_receipts, expected_sha: str=BASE_SHA,
           expected_tag=None, expected_source=None, expected_base_pages=None):
    """Build from previously verified complete native capture bundle; no source mutation."""
    if output.exists() or manifest_output.exists() or output.resolve()==manifest_output.resolve():
        raise ValueError("Destinations must be new distinct files")
    if set(captures)!=set(PROFILES) or set(receipts)!=set(PROFILES):
        raise ValueError("All six native profiles required")
    if (identity.get("tag")!=(expected_tag or TAG) or identity.get("source")!=(expected_source or SOURCE_SHA)
            or not SHA40.fullmatch(identity.get("recipe",""))
            or not SHA64.fullmatch(identity.get("releaseKey",""))):
        raise ValueError("Invalid app/widget atlas identity")
    if set(widget_receipts)!=set(WIDGET_DEVICES) or not widget_rows:
        raise ValueError("All four native widget device proofs required")
    if any(receipt.get("sha")!=identity["source"] for receipt in widget_receipts.values()):
        raise ValueError("Widget source receipt does not match exact release")
    meta,document,prefix,pages,filemeta=safe_base(base,expected_sha)
    if (expected_base_pages is not None and len(pages)!=expected_base_pages
            or expected_base_pages is None and expected_sha==BASE_SHA and len(pages)!=BASE_PAGES):
        raise ValueError("Unexpected historical page count")
    old_title=document["name"]
    version=identity["tag"].removeprefix("v")
    beta=version.rsplit("-",1)[-1]
    title=f"Journal · {version} · Интерфейс и системные виджеты"
    meta["files"][0]["name"]=title
    document["name"]=title
    # Current index/widget/app pages are first. Historic page records shift
    # their index only; old names, IDs, children, media and payload are preserved.
    key=identity["releaseKey"]
    manifest={"schema":"journal-penpot-app-widget-append-v2","identity":identity,
              "baseSHA256":expected_sha,"baseTitle":old_title,"basePages":len(pages),
              "basePreservation":"all original ZIP entries unchanged except document/manifest titles and +19 historical page indices",
              "widgetEvidence":"exact release native SwiftUI ImageRenderer and RemoteViews emulator captures, not physical devices",
              "receipts":receipts,"widgetReceipts":widget_receipts,"pages":[],"images":[]}
    created_at=datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00","Z")
    from penpot_beta25_widgets import build_widget_pages
    widget_args = {} if identity["tag"] == TAG else {"tag": identity["tag"]}
    (new_pages, all_shapes, widget_images, pending_media,
     pending_objects) = build_widget_pages(widget_rows, key, created_at, **widget_args)
    if len(new_pages)!=2 or [p["index"] for p in new_pages]!=[1,2]:
        raise ValueError("Widget current page indices must be one and two")
    if len({p["id"] for p in new_pages})!=2 or set(all_shapes)!={p["id"] for p in new_pages}:
        raise ValueError("Widget page/shape inventory mismatch")
    if len(widget_images)!=len(widget_rows) or len(widget_images)!=len(pending_media):
        raise ValueError("Incomplete widget image/media inventory")
    native_keys=("profile","path","sha256","width","height")
    row_inventory={tuple(row[k] for k in native_keys) for row in widget_rows}
    image_inventory={tuple(row[k] for k in native_keys) for row in widget_images}
    if row_inventory!=image_inventory or len(row_inventory)!=len(widget_rows):
        raise ValueError("Widget originals changed or duplicated by page builder")
    for row in widget_images:
        if row["profile"] not in WIDGET_DEVICES:
            raise ValueError("Unknown widget profile")
    manifest["images"].extend(widget_images)
    page_content=[]
    widget_platforms=({"iPhone","iPad"},{"pixel_6","pixel_tablet"})
    for p,devices,profile in zip(new_pages,widget_platforms,("widget-ios","widget-android")):
        subset=[r for r in widget_images if r["pageId"]==p["id"]]
        if not subset or {r["profile"] for r in subset}!=devices:
            raise ValueError("Widget page missing native devices or mixed platform")
        manifest["pages"].append({**p,"profile":profile,"section":"Виджеты","sceneCount":len(subset)})
        page_content.append((p["name"],p["id"],len(subset),p["index"]))
    for profile in PROFILES:
        device,dims,files=captures[profile]
        scenes=sorted({Path(rel).stem for rel in files})
        if set(files)!={f"{mode}/{scene}.png" for mode in MODES for scene in scenes}:
            raise ValueError(f"Unpaired light/dark route: {profile}")
        if receipts[profile].get("sceneCount")!=len(files):
            raise ValueError("App source receipt/image count mismatch")
        if profile in ("portrait","android"):
            sections=[(g,[s for s in scenes if group_for(s)==g]) for g in GROUPS]
        else:
            sections=[(PLATFORM[profile][1],scenes)]
        if any(not names for _,names in sections):
            raise ValueError(f"Empty required route group: {profile}")
        for section,names in sections:
            label_name=f"{PLATFORM[profile][0]} · {section}"
            page_name=f"{beta}  {label_name} · Нативные экраны"
            pg=uid(key,"page",profile,section)
            pgmeta={"id":pg,"name":page_name,"index":1+len(new_pages)}
            new_pages.append(pgmeta)
            manifest["pages"].append({**pgmeta,"profile":profile,"section":section,"sceneCount":len(names)*2})
            root=frame(ROOT,pg,ROOT,ROOT,"Root Frame",0,0,.01,.01,color="#FFFFFF")
            shapes={ROOT:root}
            all_shapes[pg]=shapes
            # 3 pairs across portrait pages; landscape pairs stack one row per scenario.
            maxw=420 if dims[0]<dims[1] else 900
            scale=maxw/dims[0]
            iw=maxw; ih=dims[1]*scale
            tilew=iw*2+72; tileh=ih+146
            columns=3 if dims[0]<dims[1] else 2
            totalw=columns*tilew+(columns-1)*32+96
            header=uid(key,pg,"header")
            shapes[header]=frame(header,pg,ROOT,ROOT,"Проверенные оригиналы",48,48,totalw-96,170)
            root["shapes"].append(header)
            def text_in(parent, suffix, copy, x,y,w,h,size=22,weight=500,color="#26334F"):
                sid=uid(key,pg,parent,suffix)
                if sid in shapes: raise ValueError("Duplicate shape ID")
                shapes[sid]=label(sid,pg,parent,copy,x,y,w,h,copy,size=size,weight=weight,color=color)
                shapes[parent]["shapes"].append(sid)
                return sid
            text_in(header,"title",label_name,72,64,totalw-144,50,36,700)
            descriptor=f'{device["model"]} · {device["environment"]} · {dims[0]} × {dims[1]} px · {len(names)*2} кадров'
            text_in(header,"device",descriptor,72,120,totalw-144,35,22,500)
            text_in(header,"commit",f'{identity["tag"]} · {identity["source"]} · оригиналы, не макеты',
                    72,157,totalw-144,38,19,400)
            for i,scene in enumerate(names):
                x=48+(i%columns)*(tilew+32); y=250+(i//columns)*(tileh+32)
                scene_frame=uid(key,pg,"scene",scene)
                shapes[scene_frame]=frame(scene_frame,pg,ROOT,ROOT,scene,x,y,tilew,tileh)
                root["shapes"].append(scene_frame)
                text_in(scene_frame,"scene",scene,x+20,y+16,tilew-40,45,29,700)
                for j,mode in enumerate(MODES):
                    rel=f"{mode}/{scene}.png"; path,sha=files[rel]
                    if not SHA64.fullmatch(sha) or digest(path)!=sha:
                        raise ValueError(f"Capture changed after verification: {profile}/{rel}")
                    image_name=f"{beta.replace('.', '')}-{profile}-{mode}-{scene}.png"
                    bx=x+20+j*(iw+32); by=y+105
                    text_in(scene_frame,mode,THEMES[mode],bx,y+65,iw,36,22,500)
                    media_id=uid(key,"media",profile,rel)
                    object_id=uid(key,"blob",sha)
                    sid=uid(key,pg,"image",scene,mode)
                    shapes[sid]=image_shape(sid,pg,scene_frame,image_name,bx,by,iw,ih,media_id,dims)
                    shapes[scene_frame]["shapes"].append(sid)
                    if media_id in pending_media: raise ValueError("Duplicate media id")
                    pending_media[media_id]={"id":media_id,"width":dims[0],"height":dims[1],
                        "name":image_name,"mtype":"image/png","mediaId":object_id,"isLocal":True,"createdAt":created_at}
                    if object_id in pending_objects and pending_objects[object_id][1]!=sha:
                        raise ValueError("Object UUID collision")
                    pending_objects.setdefault(object_id,(path,sha))
                    manifest["images"].append(dict(profile=profile,section=section,theme=mode,scene=scene,
                        path=rel,sha256=sha,width=dims[0],height=dims[1],pageId=pg,
                        frameId=scene_frame,imageId=sid,mediaId=media_id,objectId=object_id,
                        x=bx,y=by,frameWidth=iw,frameHeight=ih))
            page_content.append((page_name, pg, len(names)*2, pgmeta["index"]))
    # The current index is the first page, then two widget pages then app.
    pg=uid(key,"page","index")
    idx={"id":pg,"name":f"{beta}  00 · Индекс актуальных экранов","index":0}
    root=frame(ROOT,pg,ROOT,ROOT,"Root Frame",0,0,.01,.01,color="#FFFFFF")
    shapes={ROOT:root}
    panel=uid(key,pg,"panel")
    shapes[panel]=frame(panel,pg,ROOT,ROOT,"Индекс проверенных кадров",48,48,1800,230+len(page_content)*72)
    root["shapes"].append(panel)
    def index_label(suffix,copy,x,y,w,h,size=24,weight=500):
        sid=uid(key,pg,suffix)
        shapes[sid]=label(sid,pg,panel,copy,x,y,w,h,copy,size=size,weight=weight)
        shapes[panel]["shapes"].append(sid)
    index_label("title",f"Journal · {version}",84,74,1720,66,44,700)
    index_label("identity",f'Проверенные нативные экраны · {identity["source"]}',84,140,1720,45,26)
    index_label("preservation",f'Все {len(pages)} предыдущих страниц сохранены после новых; снимки приложения и виджетов · {beta}',84,188,1720,42,24)
    for i,(name,_,count,position) in enumerate(page_content):
        y=248+i*72
        index_label(str(i),f'{position:02d} · {name} · {count} кадров',84,y,1720,54,24)
    all_shapes[pg]=shapes
    new_pages.insert(0,idx)
    manifest["pages"].insert(0,{**idx,"profile":"index","sceneCount":0})
    manifest["widgetImageCount"]=len(widget_images)
    manifest["nativeImageCount"]=len(manifest["images"])-len(widget_images)
    manifest["newPages"]=len(new_pages)
    manifest["newMediaCount"]=len(pending_media)
    manifest["newObjectCount"]=len(pending_objects)
    expected_images=sum(len(value[2]) for value in captures.values())
    if (expected_images!=manifest["nativeImageCount"]
            or expected_images+len(widget_images)!=len(pending_media)
            or len(new_pages)!=CURRENT_PAGES or [p["index"] for p in new_pages]!=list(range(CURRENT_PAGES))
            or len({p["id"] for p in new_pages})!=CURRENT_PAGES):
        raise ValueError("Incomplete or ambiguous native capture inventory")
    image_keys={(r["profile"],r["path"]) for r in manifest["images"]}
    if len(image_keys)!=len(manifest["images"]):
        raise ValueError("Duplicate original image identity")
    if ({r["mediaId"] for r in manifest["images"]}!=set(pending_media)
            or len({r["mediaId"] for r in manifest["images"]})!=len(manifest["images"])
            or {r["objectId"] for r in manifest["images"]}!=set(pending_objects)
            or len({(r["pageId"],r["imageId"]) for r in manifest["images"]})!=len(manifest["images"])):
        raise ValueError("Image, media or object inventory mismatch")
    # Check every original object once; mapping must not fabricate digest or
    # dimensions, and duplicate-content object IDs must have one exact geometry.
    object_info={}
    for row in manifest["images"]:
        oid=row["objectId"]
        expected=(row["sha256"],row["width"],row["height"])
        if oid in object_info and object_info[oid]!=expected:
            raise ValueError("Content-addressed image has conflicting digests or dimensions")
        object_info[oid]=expected
    for oid,(path,sha) in pending_objects.items():
        expected,w,h=object_info[oid]
        if (not SHA64.fullmatch(sha) or sha!=expected or path.is_symlink()
                or not path.is_file() or digest(path)!=sha):
            raise ValueError("Original object changed after verification")
        with path.open("rb") as stream:
            header=stream.read(24)
        if (len(header)!=24 or header[:16]!=bytes.fromhex("89504e470d0a1a0a0000000d49484452")
                or struct.unpack(">II",header[16:])!=(w,h)):
            raise ValueError("Original object PNG dimensions mismatch")
    # Write adjacent temporary files, verify before atomic rename; never overwrite existing files.
    output.parent.mkdir(parents=True,exist_ok=True)
    manifest_output.parent.mkdir(parents=True,exist_ok=True)
    tmpzip=None; tmpmanifest=None
    try:
        with tempfile.NamedTemporaryFile(prefix=".penpot-build-",suffix=".penpot",dir=output.parent,delete=False) as t:
            tmpzip=Path(t.name)
        with zipfile.ZipFile(base) as old, zipfile.ZipFile(tmpzip,"w",allowZip64=True) as result:
            for info in old.infolist():
                name=info.filename
                if name=="manifest.json":
                    add_record(result,name,meta)
                elif name==filemeta:
                    add_record(result,name,document)
                elif name.startswith(prefix+"pages/") and name.count("/")==3 and name.endswith(".json"):
                    historical=json.loads(old.read(name))
                    historical["index"]+=CURRENT_PAGES
                    add_record(result,name,historical)
                else:
                    # Preserve uncompressed bytes, file metadata and compression method.
                    with old.open(info) as src, result.open(copy(info),"w",force_zip64=info.file_size>=2**31) as dst:
                        shutil.copyfileobj(src,dst,1024*1024)
            for page in new_pages:
                pbase=prefix+"pages/"+page["id"]
                add_record(result,pbase+".json",page)
                for sid,shape in all_shapes[page["id"]].items():
                    add_record(result,pbase+"/"+sid+".json",shape)
            for mid,record in pending_media.items():
                add_record(result,prefix+"media/"+mid+".json",record)
            for oid,(path,sha) in pending_objects.items():
                add_record(result,"objects/"+oid+".json",{"id":oid,"bucket":"file-media-object",
                    "contentType":"image/png","size":path.stat().st_size})
                add_record(result,"objects/"+oid+".png",path)
        validate_output(base,tmpzip,prefix,filemeta,manifest,new_pages,all_shapes)
        manifest["outputSHA256"]=digest(tmpzip)
        manifest["outputBytes"]=tmpzip.stat().st_size
        with tempfile.NamedTemporaryFile(prefix=".penpot-manifest-",suffix=".json",
                                          dir=manifest_output.parent,delete=False) as t:
            tmpmanifest=Path(t.name)
            t.write((json.dumps(manifest,ensure_ascii=False,indent=2,sort_keys=True)+"\n").encode())
        # Hard-link final names atomically with no overwrite; delete first output on second name failure.
        os.link(tmpzip,output)
        try:
            os.link(tmpmanifest,manifest_output)
        except BaseException:
            output.unlink()
            raise
    finally:
        if tmpzip is not None: tmpzip.unlink(missing_ok=True)
        if tmpmanifest is not None: tmpmanifest.unlink(missing_ok=True)
    return manifest


def validate_output(base, output, prefix, filemeta, manifest, new_pages, all_shapes):
    """Check all historical data and current references, geometry and original PNG SHA."""
    with zipfile.ZipFile(base) as old, zipfile.ZipFile(output) as out:
        names=out.namelist()
        if len(names)!=len(set(names)):
            raise ValueError("Duplicate output record")
        expected_new={prefix+"pages/"+p["id"]+".json" for p in new_pages}
        expected_new|={prefix+"pages/"+pg+"/"+sid+".json" for pg,shapes in all_shapes.items() for sid in shapes}
        for image in manifest["images"]:
            expected_new.add(prefix+"media/"+image["mediaId"]+".json")
            expected_new.add("objects/"+image["objectId"]+".json")
            expected_new.add("objects/"+image["objectId"]+".png")
        if set(old.namelist()) & expected_new:
            raise ValueError("Current evidence collides with historical archive")
        if set(names)!=set(old.namelist())|expected_new:
            raise ValueError("Output records do not match base and addition inventory")
        if out.testzip() is not None:
            raise ValueError("Output ZIP CRC validation failed")
        for prior in old.infolist():
            n=prior.filename
            if n in {"manifest.json",filemeta}:
                a=json.loads(old.read(n)); b=json.loads(out.read(n))
                if n=="manifest.json": a["files"][0]["name"]=b["files"][0]["name"]
                else: a["name"]=b["name"]
                if a!=b: raise ValueError("Base metadata modified beyond title")
                continue
            if n.startswith(prefix+"pages/") and n.count("/")==3 and n.endswith(".json"):
                before=json.loads(old.read(n)); after=json.loads(out.read(n))
                before["index"]+=CURRENT_PAGES
                if before!=after:
                    raise ValueError("Historical page changed beyond index shift: "+n)
                continue
            # Exact byte hash checks; not merely size/CRC equivalence.
            with old.open(prior) as stream, out.open(n) as actual:
                if hashlib.file_digest(stream,"sha256").digest()!=hashlib.file_digest(actual,"sha256").digest():
                    raise ValueError("Base record changed: "+n)
        page_prefix=prefix+"pages/"
        indices=sorted(json.loads(out.read(n))["index"] for n in names
                       if n.startswith(page_prefix) and n.count("/")==3 and n.endswith(".json"))
        if indices!=list(range(manifest["basePages"]+CURRENT_PAGES)):
            raise ValueError("Noncontiguous or duplicate page indices")
        for page in new_pages:
            pg=page["id"]; basepath=prefix+"pages/"+pg
            if json.loads(out.read(basepath+".json"))!=page:
                raise ValueError("Page metadata mismatch")
            shapes=all_shapes[pg]
            reached={ROOT}; pending=[ROOT]
            while pending:
                parent=pending.pop()
                shape=json.loads(out.read(basepath+"/"+parent+".json"))
                if shape!=shapes[parent] or shape["pageId"]!=pg:
                    raise ValueError("Shape/page mismatch")
                for sid in shape.get("shapes",[]):
                    if sid in reached or sid not in shapes or shapes[sid]["parentId"]!=parent:
                        raise ValueError("Duplicate or disconnected shape")
                    child=shapes[sid]
                    if child["frameId"]!=parent:
                        raise ValueError("Wrong frameId")
                    if parent!=ROOT and (child["x"]<shape["x"] or child["y"]<shape["y"]
                        or child["x"]+child["width"]>shape["x"]+shape["width"]+1e-6
                        or child["y"]+child["height"]>shape["y"]+shape["height"]+1e-6):
                        raise ValueError("Child lies outside containing frame")
                    reached.add(sid);pending.append(sid)
            if set(shapes)!=reached:
                raise ValueError("Orphan shape")
        checked={}
        for image in manifest["images"]:
            pg=image["pageId"]; sid=image["imageId"]; mid=image["mediaId"]; oid=image["objectId"]
            shape=all_shapes[pg][sid]
            media=json.loads(out.read(prefix+"media/"+mid+".json"))
            blob=json.loads(out.read("objects/"+oid+".json"))
            dim=(image["width"],image["height"])
            fill=shape["fills"][0]["fillImage"]
            if (shape["parentId"]!=image["frameId"]
                or (shape["x"],shape["y"],shape["width"],shape["height"])!=(image["x"],image["y"],image["frameWidth"],image["frameHeight"])
                or media["id"]!=mid or fill["id"]!=mid or media["mediaId"]!=oid or (media["width"],media["height"])!=dim
               or (fill["width"],fill["height"])!=dim or blob["id"]!=oid
               or blob["size"]!=out.getinfo("objects/"+oid+".png").file_size
               or not fill["keepAspectRatio"]
               or not math.isclose(shape["width"]/shape["height"],dim[0]/dim[1],rel_tol=1e-9)):
                raise ValueError("Invalid image/media/geometry binding")
            if oid not in checked:
                with out.open("objects/"+oid+".png") as file:
                    checked[oid]=hashlib.file_digest(file,"sha256").hexdigest()
            if checked[oid]!=image["sha256"]:
                raise ValueError("Original PNG SHA mismatch")


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    for name in ("base","app","root","widgets","output","manifest"):
        parser.add_argument("--"+name,type=Path,required=True)
    parser.add_argument("--recipe-root",type=Path)
    for name in ("tag","source","recipe","key"):
        parser.add_argument("--"+name,required=True)
    args=parser.parse_args()
    app=args.app.resolve()
    recipe_root=(args.recipe_root or app).resolve()
    captures,receipts=verified_inputs(app,recipe_root,args.root.resolve(),args.tag,args.source,args.recipe,args.key)
    from penpot_beta25_widgets import load_widgets
    widget_rows,widget_receipts=load_widgets(args.widgets.resolve(),args.source,app=app)
    result=append(args.base,args.output,args.manifest,captures,receipts,
                  dict(tag=args.tag,source=args.source,recipe=args.recipe,releaseKey=args.key),
                  widget_rows=widget_rows,widget_receipts=widget_receipts)
    print(json.dumps({k:result[k] for k in ("nativeImageCount","widgetImageCount","newPages","outputSHA256","outputBytes")},sort_keys=True))

if __name__=="__main__":
    main()
