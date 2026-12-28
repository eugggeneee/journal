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
    # New beta captures are actual in-app states named without a system
    # launcher/widget prefix. Map only the explicitly registered route families.
    if re.fullmatch(r"(?:settings|appearance|absence-settings|settings-extensions)-artwork-(?:0[1-9]|10)", scene):
        return GROUPS[4]
    if scene in {"settings-extensions", "settings-extensions-catalog", "settings-extensions-privacy", "settings-extensions-help", "settings-extensions-help-details"} or re.fullmatch(
            r"settings-extension-(?:now|schedule|tasks|grades|absences|week|actions)(?:-details)?", scene):
        return GROUPS[4]
    if re.fullmatch(r"subject-artwork-(?:empty-)?(?:0[1-9]|10)", scene):
        return GROUPS[2]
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


def verified_inputs(app, recipe_root, root, tag, source, recipe, key):
    if tag!=TAG or not SHA40.fullmatch(source) or not SHA40.fullmatch(recipe) or not SHA64.fullmatch(key):
        raise ValueError("Invalid beta.23 exact identity")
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


def append(base: Path, output: Path, manifest_output: Path, captures, receipts,
           identity: dict, *, expected_sha: str=BASE_SHA):
    """Build from previously verified complete native capture bundle; no source mutation."""
    if output.exists() or manifest_output.exists() or output.resolve()==manifest_output.resolve():
        raise ValueError("Destinations must be new distinct files")
    if set(captures)!=set(PROFILES) or set(receipts)!=set(PROFILES):
        raise ValueError("All six native profiles required")
    meta,document,prefix,pages,filemeta=safe_base(base,expected_sha)
    old_title=document["name"]
    title="Journal · 1.1.1-beta.23 · Интерфейс и системные виджеты"
    meta["files"][0]["name"]=title
    document["name"]=title
    # Base title alone changes. Page records remain byte-identical including their indices;
    # newer pages are explicitly indexed at the end and all old widgets retain beta.22 labels.
    key=identity["releaseKey"]
    manifest={"schema":"journal-penpot-app-append-v1","identity":identity,
              "baseSHA256":expected_sha, "baseTitle":old_title,"basePages":len(pages),
              "basePreservation":"all original ZIP entries unchanged except document and manifest titles",
              "widgetEvidence":"existing beta.22 native widget pages retained; not relabeled beta.23",
              "receipts":receipts,"pages":[],"images":[]}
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
            page_name=f"beta.23  {label_name} · Нативные экраны"
            pg=uid(key,"page",profile,section)
            pgmeta={"id":pg,"name":page_name,"index":len(pages)+1+len(new_pages)}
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
                    image_name=f"beta23-{profile}-{mode}-{scene}.png"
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
    # Index appended before new pages, navigable via page names and editable text rows.
    pg=uid(key,"page","index")
    idx={"id":pg,"name":"beta.23  00 · Индекс актуальных экранов","index":len(pages)}
    root=frame(ROOT,pg,ROOT,ROOT,"Root Frame",0,0,.01,.01,color="#FFFFFF")
    shapes={ROOT:root}
    panel=uid(key,pg,"panel")
    shapes[panel]=frame(panel,pg,ROOT,ROOT,"Индекс проверенных кадров",48,48,1800,230+len(page_content)*72)
    root["shapes"].append(panel)
    def index_label(suffix,copy,x,y,w,h,size=24,weight=500):
        sid=uid(key,pg,suffix)
        shapes[sid]=label(sid,pg,panel,copy,x,y,w,h,copy,size=size,weight=weight)
        shapes[panel]["shapes"].append(sid)
    index_label("title","Journal · 1.1.1-beta.23",84,74,1720,66,44,700)
    index_label("identity",f'Проверенные нативные экраны · {identity["source"]}',84,140,1720,45,26)
    index_label("preservation",f'Все {len(pages)} предыдущих страниц сохранены; виджеты · beta.22',84,188,1720,42,24)
    for i,(name,_,count,position) in enumerate(page_content):
        y=248+i*72
        index_label(str(i),f'{position+1:02d} · {name} · {count} кадров',84,y,1720,54,24)
    all_shapes[pg]=shapes
    new_pages.insert(0,idx)
    manifest["pages"].insert(0,{**idx,"profile":"index","sceneCount":0})
    manifest["nativeImageCount"]=len(manifest["images"])
    manifest["newPages"]=len(new_pages)
    manifest["newMediaCount"]=len(pending_media)
    manifest["newObjectCount"]=len(pending_objects)
    expected_images=sum(len(value[2]) for value in captures.values())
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
    """Check all base records byte-for-byte, all new references, geometry and original PNG SHA."""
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
