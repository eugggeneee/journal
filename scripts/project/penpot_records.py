"""Penpot geometry, serialization and read-only export inspection helpers."""
from __future__ import annotations
import hashlib,json,math,re,shutil,stat,subprocess,uuid,zipfile
from pathlib import Path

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


def inspect_export(base, expected_sha, *, allow_empty=False):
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
        if (not pages and not allow_empty) or sorted(p["index"] for p in pages)!=list(range(len(pages))):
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


def inspect_template(base, expected_sha):
    """Reject every payload record, even if the historical pages were removed."""
    meta,doc,prefix,pages,metadata=inspect_export(base,expected_sha,allow_empty=True)
    with zipfile.ZipFile(base) as archive:
        if pages or set(archive.namelist())!={"manifest.json",metadata}:
            raise ValueError("Current-only format template cannot carry historical pages, media or objects")
    if meta.get("relations",[]) or doc.get("isShared",False):
        raise ValueError("Current format template cannot depend on linked libraries")
    # Only the canonical format metadata is accepted. An arbitrary metadata
    # file must not carry hidden old components/assets or alternate feature data.
    canonical=json.loads((Path(__file__).with_name("penpot_format_template.json")).read_text())
    fid=meta["files"][0]["id"]
    canonical["manifest"]["generatedBy"]="journal-native-atlas/1"
    canonical["manifest"]["files"][0]["id"]=fid
    canonical["document"]["id"]=fid
    if meta!=canonical["manifest"] or doc!=canonical["document"]:
        raise ValueError("Current format template metadata differs")
    return meta,doc,prefix,metadata
