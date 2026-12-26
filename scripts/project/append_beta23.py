"""Append verified native Journal beta.23 app captures to the exact beta.22 Penpot atlas.

Run only after public release identity and original capture receipts are verified.
The originals remain raster evidence; labels, frame groups and index are editable.
Every base ZIP record except manifest and file title is copied byte-for-byte.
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
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import uuid
import zipfile

BASE_SHA = "3fc10d4d19bdc01651044dd630d438d23636a8dbcaa98f1bd28627814041e48a"
TAG = "v1.1.1-beta.23"
PROFILES = ("portrait", "android", "iphone", "ipad", "pixel", "tablet")
PLATFORM = {
    "portrait": ("iOS", "Телефон"),
    "android": ("Android", "Телефон"),
    "iphone": ("iOS", "Телефон · альбомная"),
    "ipad": ("iOS", "Планшет · альбомная"),
    "pixel": ("Android", "Телефон · альбомная"),
    "tablet": ("Android", "Планшет · альбомная"),
}
MODES = ("light", "dark")
THEMES = {"light": "Светлая", "dark": "Тёмная"}
GROUPS = (
    "Главная", "Расписание", "Отметки и пропуски",
    "Задания и пометки", "Настройки", "Первый запуск",
)
ROOT = "00000000-0000-0000-0000-000000000000"
STAMP = (2026, 12, 25, 12, 0, 0)
UUID_NS = uuid.UUID("c827cd06-6514-5c31-8e1c-027be406107d")
SHA40 = re.compile(r"[0-9a-f]{40}")
SHA64 = re.compile(r"[0-9a-f]{64}")
IDENTITY = {"a": 1, "b": 0, "c": 0, "d": 1, "e": 0, "f": 0}


def digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def encode(obj) -> bytes:
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":"), allow_nan=False).encode("utf-8")


def group_for(scene: str) -> str:
    """Assign every native route once, fail closed for newly introduced unknown routes."""
    if scene.startswith(("welcome-", "intro-")):
        return GROUPS[5]
    if scene.startswith("home-") or scene == "home":
        return GROUPS[0]
    if scene in {"appearance", "appearance-oled", "behavior", "data", "group", "layout",
                 "notifications", "settings", "theme-picker", "schedule-settings",
                 "absence-settings", "bell-editor", "bell-time-picker"} or scene.startswith(("bells-", "transparency-")):
        return GROUPS[4]
    if scene.startswith(("schedule", "teacher-schedule", "weekend-strip")) or scene in {"date-picker", "lesson"}:
        return GROUPS[1]
    if scene.startswith(("grade", "absence")) or scene in {"subject", "whole-day"}:
        return GROUPS[2]
    if scene.startswith(("task", "mark", "note", "reminder")) or scene == "rest-day-mark":
        return GROUPS[3]
    raise ValueError(f"Unclassified route: {scene}")


def uid(release_key: str, *parts: str) -> str:
    return str(uuid.uuid5(UUID_NS, "\0".join((release_key, *parts))))


def geometry(shape_id, page, parent, frame_id, name, kind, x, y, width, height):
    if not all(math.isfinite(v) for v in (x, y, width, height)) or width <= 0 or height <= 0:
        raise ValueError("Invalid shape geometry")
    return dict(id=shape_id, name=name, type=kind, x=x, y=y, width=width, height=height, rotation=0,
                selrect=dict(x=x, y=y, x1=x, y1=y, x2=x+width, y2=y+height, width=width, height=height),
                points=[dict(x=x,y=y),dict(x=x+width,y=y),dict(x=x+width,y=y+height),dict(x=x,y=y+height)],
                transform=IDENTITY.copy(), transformInverse=IDENTITY.copy(), parentId=parent,
                frameId=frame_id, pageId=page, flipX=None, flipY=None, proportion=width/height)


def frame(shape_id, page, parent, frame_id, name, x,y,w,h, *, color="#F1EFF6"):
    return {**geometry(shape_id,page,parent,frame_id,name,"frame",x,y,w,h), "strokes": [],
            "proportionLock": False, "r1": 0,"r2": 0,"r3": 0,"r4": 0,
            "fills": [{"fillColor":color,"fillOpacity":1}], "shapes":[], "hideFillOnExport":False}


def label(shape_id,page,parent,name,x,y,w,h,copy,*,size=22,weight=500,color="#26334F"):
    return {**geometry(shape_id,page,parent,parent,name,"text",x,y,w,h),
            "growType":"fixed","content":{"type":"root","verticalAlign":"top","children":[
                {"type":"paragraph-set","children":[{"type":"paragraph","lineHeight":"1.22","children":[
                    {"lineHeight":"1.22","fontStyle":"normal","textTransform":"none","fontId":"gfont-roboto",
                     "fontSize":str(size),"fontWeight":str(weight),"fontVariantId":str(weight),
                     "letterSpacing":"0","fills":[{"fillColor":color,"fillOpacity":1}],
                     "fontFamily":"Roboto","text":copy}]}]}]}}


def image_shape(shape_id,page,parent,name,x,y,w,h,media_id,dimensions):
    return {**geometry(shape_id,page,parent,parent,name,"rect",x,y,w,h),
            "strokes":[], "proportionLock":True,"r1":0,"r2":0,"r3":0,"r4":0,
            "fills":[{"fillImage":{"id":media_id,"width":dimensions[0],"height":dimensions[1],
                                  "name":name,"mtype":"image/png","keepAspectRatio":True}}]}


def add_record(result: zipfile.ZipFile, path: str, data):
    if path in result.NameToInfo:
        raise ValueError(f"Duplicate Penpot path {path}")
    info = zipfile.ZipInfo(path, STAMP)
    info.compress_type = zipfile.ZIP_DEFLATED
    info.external_attr = (stat.S_IFREG | 0o644) << 16
    if isinstance(data, Path):
        with result.open(info, "w", force_zip64=True) as dst, data.open("rb") as src:
            shutil.copyfileobj(src,dst,1024*1024)
    else:
        result.writestr(info,encode(data),compresslevel=6)


def safe_base(base, expected_sha):
    if base.is_symlink() or not base.is_file() or digest(base)!=expected_sha:
        raise ValueError("Wrong Penpot base SHA-256")
    with zipfile.ZipFile(base) as archive:
        records = archive.infolist()
        names = [item.filename for item in records]
        if len(set(names)) != len(names) or any(
                n.startswith("/") or "\\" in n or ".." in n.split("/")
                or stat.S_ISLNK(item.external_attr >> 16)
                for n,item in zip(names,records)):
            raise ValueError("Unsafe/duplicate Penpot records")
        manifest=json.loads(archive.read("manifest.json"))
        if manifest.get("type")!="penpot/export-files" or manifest.get("version")!=1 or len(manifest.get("files",[]))!=1:
            raise ValueError("Unexpected base Penpot manifest")
        file_id=manifest["files"][0]["id"]
        uuid.UUID(file_id)
        metadata=f"files/{file_id}.json"
        prefix=f"files/{file_id}/"
        document=json.loads(archive.read(metadata))
        if document["id"]!=file_id or document["features"]!=manifest["files"][0]["features"]:
            raise ValueError("Base file metadata inconsistent")
        pages=[json.loads(archive.read(n)) for n in names
               if n.startswith(prefix+"pages/") and n.count("/")==3 and n.endswith(".json")]
        if not pages or sorted(p["index"] for p in pages)!=list(range(len(pages))):
            raise ValueError("Base page indices invalid")
        return manifest,document,prefix,pages,metadata


def git_head(path, sha):
    got=subprocess.check_output(["git","-C",str(path),"rev-parse","HEAD"],text=True).strip()
    if got!=sha:
        raise ValueError(f"Checked out commit does not match expected {sha}")
    # Runner's release source may have generated build staging outside tracked inputs.
    # Require exact source and recipe checked-out tracked files (never permit modified Python).
    if subprocess.check_output(["git","-C",str(path),"status","--porcelain","--untracked-files=no"],text=True).strip():
        raise ValueError("Tracked source/recipe checkout modified")


def verified_inputs(app, recipe_root, root, tag, source, recipe, key, *, expected_tag=TAG):
    if tag!=expected_tag or not SHA40.fullmatch(source) or not SHA40.fullmatch(recipe) or not SHA64.fullmatch(key):
        raise ValueError(f"Invalid {expected_tag} exact identity")
    git_head(app,source)
    git_head(recipe_root,recipe)
    sys.path.insert(0,str(recipe_root/"scripts/screenshots"))
    capture=importlib.import_module("app_capture")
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


# All seven families use the same semantic order on both platforms. Device
# profiles remain separate screenshots even when PNG bytes are identical.
WIDGET_KINDS=("now","schedule","tasks","grades","absences","week","actions","configuration")
WIDGET_LABELS=dict(zip(WIDGET_KINDS,("Сейчас","Расписание","Задания","Отметки","Пропуски","Неделя","Действия","Настройка")))
WIDGET_PROFILES={"ios":("iphone","ipad"),"android":("pixel","tablet")}
WIDGET_DEVICES={"iphone":"iPhone","ipad":"iPad","pixel":"Pixel 6","tablet":"Pixel Tablet"}
WIDGET_FAMILIES={
    "ios":("small","medium","large","xlPortrait","xlPad","standby","circle","rect","inline"),
    "android":("2x1","2x2","4x1","4x2","4x4","4x6","tablet","keyguard","configure"),
}


def add_widget_pages(rows, native_root, beta, key, identity, manifest, all_shapes,
                     pending_media,pending_objects,new_pages,page_content,base_count,created_at):
    """Two indexed pages, paired device profiles and grouped sizes/states.

    Preserve original PNG bytes, write one manifest row per renderer capture.
    Labels describe the actual render method, never a launcher or device test.
    """
    import struct
    grouped={}
    seen=set()
    root_path=Path(native_root).resolve()
    for row in rows:
        profile=row["profile"]
        kind=row["kind"]
        family=row["family"]
        capture_id=row["captureId"]
        width,height=row["width"],row["height"]
        sha=row["sha256"]
        path=Path(row["path"])
        platform=next((x for x,v in WIDGET_PROFILES.items() if profile in v),None)
        if (platform is None or kind not in WIDGET_KINDS or family not in WIDGET_FAMILIES[platform]
            or not re.fullmatch(r"[a-zA-Z0-9._-]{1,180}",capture_id)
            or not SHA64.fullmatch(sha) or type(width)!=int or type(height)!=int
            or not (0<width<=16384 and 0<height<=16384)):
            raise ValueError(f"Invalid native widget evidence identity: {profile}/{capture_id}")
        if (profile,capture_id) in seen:
            raise ValueError("Duplicate original widget identity")
        seen.add((profile,capture_id))
        if path.is_symlink() or not path.is_file() or not path.resolve().is_relative_to(root_path):
            raise ValueError("Widget image outside verified native root")
        rel=path.resolve().relative_to(root_path).as_posix()
        with path.open("rb") as stream:
            header=stream.read(24)
        if (len(header)!=24 or header[:16]!=bytes.fromhex("89504e470d0a1a0a0000000d49484452")
            or struct.unpack(">II",header[16:])!=(width,height) or digest(path)!=sha):
            raise ValueError(f"Native widget image changed: {profile}/{capture_id}")
        if not isinstance(row["renderer"],str) or not row["renderer"]:
            raise ValueError("Native widget renderer must be identified")
        grouped.setdefault((platform,kind,family),{})[(profile,capture_id)]=(row,rel)

    for platform,profiles in WIDGET_PROFILES.items():
        name="iOS" if platform=="ios" else "Android"
        pg=uid(key,"widgets",platform)
        page_name=f"{beta}  {name} · Системные виджеты"
        pgmeta={"id":pg,"name":page_name,"index":base_count+1+len(new_pages)}
        count=sum(len(v) for (p,_,_),v in grouped.items() if p==platform)
        for profile in profiles:
            got={k for (p,k,f),v in grouped.items() if p==platform and any(x==profile for x,_ in v)}
            expected=set(WIDGET_KINDS if platform=="android" else WIDGET_KINDS[:-1])
            if got!=expected:
                raise ValueError(f"Missing widget kinds: {profile}")
        new_pages.append(pgmeta)
        manifest["pages"].append({**pgmeta,"profile":"native-"+platform,"section":"Системные виджеты","sceneCount":count})
        page_content.append((page_name,pg,count,pgmeta["index"]))
        root=frame(ROOT,pg,ROOT,ROOT,"Root Frame",0,0,.01,.01,color="#FFFFFF")
        shapes={ROOT:root}
        all_shapes[pg]=shapes
        def add_text(parent,suffix,copy,x,y,w,h,size=22,weight=500):
            sid=uid(key,pg,parent,suffix)
            if sid in shapes: raise ValueError("Duplicate widget label ID")
            shapes[sid]=label(sid,pg,parent,copy,x,y,w,h,copy,size=size,weight=weight)
            shapes[parent]["shapes"].append(sid)
        def new_frame(suffix,copy,x,y,w,h):
            fid=uid(key,pg,suffix)
            if fid in shapes: raise ValueError("Duplicate widget frame ID")
            shapes[fid]=frame(fid,pg,ROOT,ROOT,copy,x,y,w,h)
            root["shapes"].append(fid)
            return fid

        tilew=568
        gap=24
        sectionw=tilew*4+gap*3
        # Each kind is an immediately recognisable vertical lane. Within it,
        # device pairs of the same capture remain adjacent, size by size.
        header=new_frame("header",f"{name} · {beta}",48,48,sectionw,192)
        add_text(header,"title",f"Journal · {name} · {count} оригиналов",68,64,sectionw-40,48,36,700)
        add_text(header,"method","SwiftUI ImageRenderer (симуляторы); не SpringBoard" if platform=="ios"
            else "RemoteViews-applied и Activity настроек (эмуляторы); не Launcher",68,118,sectionw-40,40,25)
        add_text(header,"source",f'{identity["tag"]} · {identity["source"]} · физические устройства не проверены',
                 68,170,sectionw-40,38,21)
        for kind_index,kind in enumerate(WIDGET_KINDS):
            families=[f for f in WIDGET_FAMILIES[platform] if (platform,kind,f) in grouped]
            if not families: continue
            anchor=48+kind_index*(sectionw+108)
            top=278
            heading=new_frame(f"{kind}:title",WIDGET_LABELS[kind],anchor,top,sectionw,100)
            add_text(heading,"kind",f"{kind_index+1:02d} · {WIDGET_LABELS[kind]}",anchor+22,top+22,sectionw-44,58,39,700)
            top+=124
            for family in families:
                entries=grouped[(platform,kind,family)]
                heading=new_frame(f"{kind}:{family}:title",family,anchor,top,sectionw,68)
                add_text(heading,"family",f"{family} · {len(entries)} кадров",anchor+20,top+16,sectionw-40,41,27,700)
                top+=92
                def order(capture_id):
                    # The normal showcase comes before text-size and state matrices.
                    ending=capture_id.rsplit("-",1)[-1]
                    return (0 if ending=="light" else 1 if ending=="dark" else 2,capture_id)
                ids=sorted({cid for _,cid in entries},key=order)
                for start in range(0,len(ids),2):
                    batch=[]
                    for pair,cid in enumerate(ids[start:start+2]):
                        for index,profile in enumerate(profiles):
                            if (profile,cid) not in entries: continue
                            row,rel=entries[(profile,cid)]
                            # Never distort. Limit only the visual board size, not the image.
                            w,h=row["width"],row["height"]
                            max_height=780 if kind=="configuration" else 490
                            scale=min(1,(tilew-40)/w,max_height/h)
                            batch.append((pair*2+index,row,rel,w*scale,h*scale))
                    tileh=206+max(e[4] for e in batch)
                    for column,row,rel,iw,ih in batch:
                        profile=row["profile"]; cid=row["captureId"]
                        x=anchor+column*(tilew+gap); y=top
                        frameid=new_frame(f"{profile}:{cid}",f"{WIDGET_DEVICES[profile]} · {cid}",x,y,tilew,tileh)
                        add_text(frameid,"device",WIDGET_DEVICES[profile]+f' · {row["width"]} × {row["height"]} px',x+20,y+13,tilew-40,30,22,700)
                        add_text(frameid,"capture",cid,x+20,y+50,tilew-40,58,18,500)
                        details=" · ".join(str(row[k]) for k in ("fixture","textScale","renderMode") if row.get(k))
                        add_text(frameid,"fixture",details,x+20,y+110,tilew-40,38,17)
                        add_text(frameid,"renderer",row["renderer"],x+20,y+150,tilew-40,30,17,400)
                        path=Path(row["path"]); sha=row["sha256"]
                        dims=(row["width"],row["height"]); bx=x+(tilew-iw)/2; by=y+186
                        mid=uid(key,"widget-media",profile,cid); oid=uid(key,"blob",sha); sid=uid(key,pg,"widget-image",profile,cid)
                        name_png=f'{beta.replace(".","")}-{profile}-{cid}.png'
                        shapes[sid]=image_shape(sid,pg,frameid,name_png,bx,by,iw,ih,mid,dims)
                        shapes[frameid]["shapes"].append(sid)
                        if mid in pending_media or (oid in pending_objects and pending_objects[oid][1]!=sha):
                            raise ValueError("Widget media identity collision")
                        pending_media[mid]={"id":mid,"width":dims[0],"height":dims[1],"name":name_png,"mtype":"image/png",
                                            "mediaId":oid,"isLocal":True,"createdAt":created_at}
                        pending_objects.setdefault(oid,(path,sha))
                        manifest["images"].append(dict(evidence="widget",profile=profile,section=WIDGET_LABELS[kind],
                            scene=cid,kind=kind,family=family,renderer=row["renderer"],fixture=row.get("fixture"),
                            textScale=row.get("textScale"),renderMode=row.get("renderMode"),
                            **{k:row[k] for k in ("widgetKind","settings","device") if k in row},
                            path=rel,sha256=sha,width=dims[0],height=dims[1],pageId=pg,
                            frameId=frameid,imageId=sid,mediaId=mid,objectId=oid,
                            x=bx,y=by,frameWidth=iw,frameHeight=ih))
                    top+=tileh+gap
                top+=36


def append(base: Path, output: Path, manifest_output: Path, captures, receipts,
           identity: dict, *, expected_sha: str=BASE_SHA, widget_rows=None, native_receipts=None, native_root=None,
           current_first=False):
    """Build from previously verified complete native capture bundle; no source mutation."""
    if output.exists() or manifest_output.exists() or output.resolve()==manifest_output.resolve():
        raise ValueError("Destinations must be new distinct files")
    if set(captures)!=set(PROFILES) or set(receipts)!=set(PROFILES):
        raise ValueError("All six native profiles required")
    meta,document,prefix,pages,filemeta=safe_base(base,expected_sha)
    old_title=document["name"]
    # Beta23 continues to use its original schema and preserves all historical widgets.
    # A later archive may add verified widget originals alongside the app gallery.
    include_widgets = widget_rows is not None
    if include_widgets != (native_root is not None) or include_widgets != (native_receipts is not None):
        raise ValueError("Widget originals, receipts and their root must be supplied together")
    tag=identity["tag"]
    if not re.fullmatch(r"v1\.1\.1-beta\.\d+",tag):
        raise ValueError("Unsupported atlas release tag")
    if (tag == TAG) == include_widgets or (current_first and not include_widgets):
        raise ValueError("Current widget evidence is mandatory for the new atlas schema")
    page_offset=0 if current_first else len(pages)
    version=tag[1:]
    beta=version.split("-")[1]
    title=f"Journal · {version} · Интерфейс и системные виджеты"
    meta["files"][0]["name"]=title
    document["name"]=title
    # Historical content and IDs are immutable. The new atlas can put its
    # current pages first by shifting historical indices, never rewriting shapes.
    key=identity["releaseKey"]
    manifest={"schema":"journal-penpot-app-append-v1","identity":identity,
              "baseSHA256":expected_sha, "baseTitle":old_title,"basePages":len(pages),
              "basePreservation":"all original ZIP entries unchanged except document and manifest titles",
              "widgetEvidence":"existing beta.22 native widget pages retained; not relabeled beta.23",
              "receipts":receipts,"pages":[],"images":[]}
    if include_widgets:
        manifest.update(schema="journal-penpot-app-widget-append-v1",
                        widgetEvidence=f"{tag} native app-widget renderer originals; historical beta.22 widgets retained; launcher/physical device untested",
                        nativeReceipts=native_receipts)
    if current_first:
        manifest["basePreservation"]="all original ZIP entries unchanged except document and manifest titles and historical page indices"
    all_shapes={}
    pending_media={}
    pending_objects={}
    new_pages=[]
    page_content=[]
    created_at=datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00","Z")
    for profile in PROFILES:
        device,dims,files=captures[profile]
        scenes=sorted({Path(rel).stem for rel in files})
        if set(files)!={f"{mode}/{scene}.png" for mode in MODES for scene in scenes}:
            raise ValueError(f"Unpaired light/dark route: {profile}")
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
            pgmeta={"id":pg,"name":page_name,"index":page_offset+1+len(new_pages)}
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
    app_count=len(manifest["images"])
    if include_widgets:
        for record in manifest["images"]:
            record["evidence"]="app"
        add_widget_pages(widget_rows, native_root, beta, key, identity, manifest, all_shapes, pending_media,
                         pending_objects, new_pages, page_content, page_offset, created_at)
        manifest["appImageCount"]=app_count
        manifest["widgetImageCount"]=len(manifest["images"])-app_count
    # Index precedes all current pages; beta24 also precedes historical pages.
    pg=uid(key,"page","index")
    idx={"id":pg,"name":f"{beta}  00 · Индекс актуальных экранов","index":page_offset}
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
    index_label("preservation",
                f'Все {len(pages)} предыдущих страниц сохранены; ' +
                (f'актуальные виджеты · {beta}' if include_widgets else 'виджеты · beta.22'),84,188,1720,42,24)
    for i,(name,_,count,position) in enumerate(page_content):
        y=248+i*72
        index_label(str(i),f'{position+1:02d} · {name} · {count} кадров',84,y,1720,54,24)
    all_shapes[pg]=shapes
    new_pages.insert(0,idx)
    manifest["pages"].insert(0,{**idx,"profile":"index","sceneCount":0})
    manifest["nativeImageCount"]=len(manifest["images"])
    manifest["newPages"]=len(new_pages)
    historical_shift=len(new_pages) if current_first else 0
    historical_pages={prefix+"pages/"+p["id"]+".json":p for p in pages}
    if len(historical_pages)!=len(pages):
        raise ValueError("Duplicate historical page identity")
    manifest["newMediaCount"]=len(pending_media)
    manifest["newObjectCount"]=len(pending_objects)
    expected_images=sum(len(value[2]) for value in captures.values())+(len(widget_rows) if include_widgets else 0)
    if expected_images!=manifest["nativeImageCount"] or expected_images!=len(pending_media):
        raise ValueError("Incomplete native capture inventory")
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
                elif historical_shift and name in historical_pages:
                    old_page=historical_pages[name]
                    add_record(result,name,{**old_page,"index":old_page["index"]+historical_shift})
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
        validate_output(base,tmpzip,prefix,filemeta,manifest,new_pages,all_shapes,
                        historical_shift=historical_shift)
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


def validate_output(base, output, prefix, filemeta, manifest, new_pages, all_shapes, *, historical_shift=0):
    """Check historical byte preservation, exact index shift, references and original PNG SHA."""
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
            if historical_shift and n.startswith(prefix+"pages/") and n.count("/")==3 and n.endswith(".json"):
                a=json.loads(old.read(n)); b=json.loads(out.read(n))
                a["index"]+=historical_shift
                if a!=b: raise ValueError("Historical page modified beyond index")
                continue
            # Exact byte hash checks; not merely size/CRC equivalence.
            with old.open(prior) as stream, out.open(n) as actual:
                if hashlib.file_digest(stream,"sha256").digest()!=hashlib.file_digest(actual,"sha256").digest():
                    raise ValueError("Base record changed: "+n)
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
            if (fill["id"]!=mid or media["mediaId"]!=oid or (media["width"],media["height"])!=dim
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
    for name in ("base","app","root","output","manifest"):
        parser.add_argument("--"+name,type=Path,required=True)
    parser.add_argument("--recipe-root",type=Path)
    for name in ("tag","source","recipe","key"):
        parser.add_argument("--"+name,required=True)
    args=parser.parse_args()
    app=args.app.resolve()
    recipe_root=(args.recipe_root or app).resolve()
    captures,receipts=verified_inputs(app,recipe_root,args.root.resolve(),args.tag,args.source,args.recipe,args.key)
    result=append(args.base,args.output,args.manifest,captures,receipts,
                  dict(tag=args.tag,source=args.source,recipe=args.recipe,releaseKey=args.key))
    print(json.dumps({k:result[k] for k in ("nativeImageCount","newPages","outputSHA256","outputBytes")},sort_keys=True))

if __name__=="__main__":
    main()
