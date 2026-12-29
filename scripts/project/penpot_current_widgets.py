"""Prepare current-release widget page records from authenticated native receipts.

The current-channel caller authenticates the four artifacts against the latest published release run.
This module re-runs the released revision's native evidence verifier, compares
its full receipt to the original manifest, and binds every original PNG to a
readable, platform-specific atlas frame.  Native ImageRenderer/RemoteViews
captures use synthetic classroom fixtures; they are not physical-phone or
launcher screenshots. Nothing is re-rendered or painted over in the PNGs.
"""
from __future__ import annotations

from collections import defaultdict
import json
import math
import os
import re
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile

from PIL import Image

from penpot_records import ROOT, SHA40, SHA64, digest, frame, git_head, image_shape, label, uid

DEVICES = ("iPhone", "iPad", "pixel_6", "pixel_tablet")
PLATFORMS = {"iOS": DEVICES[:2], "Android": DEVICES[2:]}
KINDS = ("now", "schedule", "tasks", "grades", "absences", "week", "actions")
KIND_LABELS = dict(zip(KINDS, ("Сейчас", "Расписание", "Задания", "Отметки",
                               "Пропуски", "Неделя", "Действия")))
DEVICE_LABELS = dict(zip(DEVICES, ("iPhone · телефон", "iPad · планшет",
                                  "Pixel 6 · телефон", "Pixel Tablet · планшет")))
FAMILIES = {
    "iOS": ("small", "medium", "large", "xlPortrait", "xlPad", "standby", "circle", "rect", "inline"),
    "Android": ("2x1", "2x2", "4x1", "4x2", "4x4", "4x6", "tablet", "keyguard", "configure"),
}
FAMILY_LABELS = {
    "small": "Малый", "medium": "Средний", "large": "Большой",
    "xlPortrait": "XL · портретный", "xlPad": "XL · iPad", "standby": "StandBy",
    "circle": "Круг · блокировка", "rect": "Прямоугольник · блокировка",
    "inline": "Строка · блокировка", "2x1": "2 × 1", "2x2": "2 × 2",
    "4x1": "4 × 1", "4x2": "4 × 2", "4x4": "4 × 4", "4x6": "4 × 6",
    "tablet": "Планшет", "keyguard": "Экран блокировки · тест host",
    "configure": "Редактор Android · Configure Activity",
}
SCALES = {"normal": "Обычный текст", "large": "Крупный текст", "maximum": "Макс. текст"}
THEMES = {"light": "Светлая", "dark": "Тёмная"}
EDITOR_INTERACTIONS = ("7 visible Cancel actions, real palette draft + native system Back, and explicit "
                       "Save preserve all other widget instances. Native maximum-size dark editor "
                       "passed fixed-control bounds.\n")

# Both pages share one type sequence and the same two-column visual grammar.
DEVICE_WIDTH = 1920
PAGE_MARGIN = 48
SECTION_PAD = 32
DEVICE_GAP = 32
PANEL_WIDTH = 2 * DEVICE_WIDTH + DEVICE_GAP + 2 * SECTION_PAD
TILE_GAP = 16
BAND_PAD = 16
BAND_HEADER = 58
TILE_LABEL_HEIGHT = 80
TILE_PAD = 14


def require(condition, message: str):
    if not condition:
        raise ValueError(message)


def _unique_pairs(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, f"Duplicate JSON key: {key}")
        result[key] = value
    return result


def _invalid_constant(value):
    raise ValueError(f"Invalid JSON constant: {value}")


def _read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=_unique_pairs,
                      parse_constant=_invalid_constant)


def _check_path(path: Path, expected_dir=False):
    try:
        mode = path.lstat().st_mode
    except FileNotFoundError as ex:
        raise ValueError(f"Missing widget evidence: {path.name}") from ex
    ok = stat.S_ISDIR(mode) if expected_dir else stat.S_ISREG(mode)
    require(ok and not stat.S_ISLNK(mode), f"Unsafe widget evidence path: {path.name}")
    return path


def _safe_relative(folder: Path, relative: str):
    require(isinstance(relative, str) and relative and "\\" not in relative,
            "Invalid widget evidence relative path")
    parts = relative.split("/")
    require(all(p not in ("", ".", "..") for p in parts), "Unsafe widget evidence relative path")
    current = folder
    for part in parts[:-1]:
        current = _check_path(current / part, True)
    return _check_path(current / parts[-1])


def _copy_verifier_inputs(folder: Path, destination: Path):
    """The native verifier writes a new manifest. Do not edit the downloaded one."""
    _check_path(folder, True)
    destination.mkdir()
    for directory, dirs, filenames in os.walk(folder, followlinks=False):
        directory = Path(directory)
        rel = directory.relative_to(folder)
        target = destination / rel
        for name in sorted(dirs):
            require("\\" not in name, "Unsafe widget evidence directory")
            _check_path(directory / name, True)
            (target / name).mkdir()
        for name in sorted(filenames):
            require("\\" not in name, "Unsafe widget evidence filename")
            original = _check_path(directory / name)
            if rel == Path(".") and name == "manifest.json":
                continue
            # The released verifier reads these files and writes only the absent
            # manifest. Hard links save IO for the thousands of unchanged PNGs;
            # a different filesystem can use copies with the same contents.
            try:
                os.link(original, target / name)
            except OSError:
                shutil.copyfile(original, target / name)


def _python(app: Path, args: list[str]) -> str:
    env = os.environ.copy()
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    env.pop("PYTHONPATH", None)
    try:
        return subprocess.check_output([sys.executable, *args], cwd=app, env=env,
                                       text=True, stderr=subprocess.STDOUT)
    except subprocess.CalledProcessError as ex:
        raise ValueError(f"Released widget verifier failed: {ex.output[-3000:]}") from ex


def _load_plans(app: Path):
    script = ("import json,sys; sys.path.insert(0,'scripts/acceptance'); "
              "from cases_v2 import manifest; "
              "print(json.dumps({d:manifest(d) for d in sys.argv[1:]}))")
    return json.loads(_python(app, ["-c", script, *DEVICES]))


def _verify_receipt(app: Path, root: Path):
    """Run unmodified release-source verifier against independent receipt output."""
    with tempfile.TemporaryDirectory(prefix="journal-widget-proof-") as temp:
        work = Path(temp)
        for device in DEVICES:
            _copy_verifier_inputs(root / device, work / device)
        _python(app, ["scripts/acceptance/verify.py", "--root", str(work), *DEVICES])
        return {device: _read_json(work / device / "manifest.json") for device in DEVICES}


def _unique_rows(records, context):
    require(isinstance(records, list), f"Missing {context} rows")
    result = {}
    for row in records:
        require(isinstance(row, dict) and isinstance(row.get("id"), str) and row["id"],
                f"Invalid {context} row")
        require(row["id"] not in result, f"Duplicate {context}: {row['id']}")
        result[row["id"]] = row
    return result


def _png_proof(folder: Path, name: str, record: dict):
    require(name.endswith(".png"), f"Non-PNG widget image: {name}")
    file = _safe_relative(folder, name)
    dims = record.get("pixels")
    sha = record.get("sha256")
    require(isinstance(dims, list) and len(dims) == 2 and
            all(type(value) is int and value > 0 for value in dims), f"Invalid widget extent: {name}")
    require(isinstance(sha, str) and SHA64.fullmatch(sha) and digest(file) == sha,
            f"Original widget PNG SHA mismatch: {folder.name}/{name}")
    with Image.open(file) as image:
        require(image.format == "PNG" and image.size == tuple(dims),
                f"Invalid widget PNG size: {folder.name}/{name}")
        image.verify()
    return file, dims[0], dims[1], sha


# The released verifier records equality-proven boundaries under expected*
# names, even though each value came from the native renderer's actual* row.
# Retain a truthful actual alias only for independently verified fields. Do not
# turn unchecked raw observations into verified design captions or metadata.
_NATIVE_BOUNDARIES = (
    ("expectedReading", "actualReading"), ("expectedUnit", "actualUnit"),
    ("expectedCache", "actualCache"), ("expectedDeviceDate", "actualDeviceDate"),
    ("expectedMotif", "actualMotif"), ("expectedLessonRows", "actualLessonRows"),
    ("expectedRail", "actualRail"),
)


def _verified_native_metadata(verified: dict, raw: dict, context: str):
    actual = {}
    def retain(field, target):
        if field not in verified:
            return
        value = verified[field]
        require(target in raw and type(raw[target]) is type(value) and raw[target] == value,
                f"Native measurement differs from verified receipt: {context}/{target}")
        require(target not in actual or (type(actual[target]) is type(value) and actual[target] == value),
                f"Conflicting native measurement receipts: {context}/{target}")
        actual[target] = value
    for expected, observed in _NATIVE_BOUNDARIES:
        retain(expected, observed)
        # Preserve direct verified aliases too: bounded lesson counts use this
        # schema; older independently verified receipts may also use it.
        retain(observed, observed)
    retain("nativeTypography", "nativeTypography")
    return actual


def _device_rows(folder: Path, source: str, proof: dict, cases: list[dict], regenerated: dict):
    device = folder.name
    apple = device in PLATFORMS["iOS"]
    renderer = "SwiftUI-ImageRenderer" if apple else "RemoteViews-applied"
    require(type(proof) is dict and proof.get("sha") == source and proof.get("captureType") == renderer
            and isinstance(proof.get("device"), str) and proof["device"].strip(),
            f"Widget evidence source/renderer mismatch: {device}")
    require(proof == regenerated, f"Native receipt changed after independent verification: {device}")
    planned = _unique_rows(cases, f"{device} plan")
    captured = _unique_rows(proof.get("captures"), f"{device} captures")
    require(planned.keys() == captured.keys(), f"Incomplete native widget matrix: {device}")
    raw = _unique_rows(_read_json(_safe_relative(folder, "rows.json")), f"{device} native ledger")
    require(raw.keys() == captured.keys(), f"Incomplete native widget ledger: {device}")
    supplementary = _unique_rows(proof.get("supplemental"), f"{device} supplemental")
    expected_supplemental = {} if apple else {kind + "-config-activity": kind for kind in KINDS}
    require(supplementary.keys() == expected_supplemental.keys(), f"Incomplete configuration Activities: {device}")
    rows = []
    for case_id, case in planned.items():
        got = captured[case_id]
        # Do not let a manifest reuse a verified PNG in a different case, theme,
        # family or options. The exact source plan is independently read above.
        checks = {"kind": case["kind"], "family": case["family"], "fixture": case["case"],
                  "settings": case["options"], "renderMode": case["mode"],
                  "textScale": case["textScale"], "renderer": renderer}
        require(all(got.get(k) == v for k, v in checks.items()),
                f"Widget matrix metadata mismatch: {device}/{case_id}")
        name = case_id + ".png"
        file, w, h, sha = _png_proof(folder, name, got)
        actual = _verified_native_metadata(got, raw[case_id], f"{device}/{case_id}")
        rows.append(dict(profile=device, path=name, file=file, sha256=sha, width=w, height=h,
                         id=case_id, **checks, **actual, theme=case["theme"], minute=case["minute"],
                         locked=case["locked"], supplemental=False, sourceRevision=source))
    for case_id, kind in expected_supplemental.items():
        got = supplementary[case_id]
        name = f"configure/{kind}.png"
        checks = {"kind": kind, "family": "configure", "fixture": "showcase-system-clock",
                  "renderer": "AVD-Production-Configure-Activity"}
        require(got.get("png") == name and all(got.get(k) == v for k, v in checks.items()),
                f"Configuration Activity metadata mismatch: {device}/{case_id}")
        file, w, h, sha = _png_proof(folder, name, got)
        rows.append(dict(profile=device, path=name, file=file, sha256=sha, width=w, height=h,
                         id=case_id, **checks, settings=None, renderMode=None, textScale=None,
                         theme=None, minute=None, locked=False, supplemental=True, sourceRevision=source))
    receipt = {"manifestSHA256": digest(folder / "manifest.json"), "captureCount": len(captured),
               "supplementalCount": len(supplementary), "device": proof["device"],
               "captureType": renderer, "sha": source,
               "notTestedHere": proof["notTestedHere"], "dayBarMeasurements": proof["dayBarMeasurements"],
               "boundHostProof": proof["boundHostProof"], "reportedTextFallbacks": proof["reportedTextFallbacks"]}
    for key in ("nativeMotifProof", "nativeRefreshAssertions", "nativeActivityBoundaryProof"):
        if key in proof:
            receipt[key] = proof[key]
    return rows, receipt



def _maximum_editor_row(folder: Path, source: str, app: Path, initial: dict):
    """The release Android probe also captured its actual dark 200% Now editor.

    This is outside the seven supplemental one-per-kind captures enumerated in
    verify.py; authenticate it via the pinned successful artifact, the exact
    release's native UIAutomator/interaction verifier, and immutable PNG bytes.
    """
    require(folder.name in PLATFORMS["Android"], "Maximum text editor is Android evidence only")
    interaction = _safe_relative(folder, "editor-interactions.txt")
    require(interaction.read_bytes() == EDITOR_INTERACTIONS.encode("utf-8"),
            f"Missing successful native editor interactions: {folder.name}")
    xml = _safe_relative(folder, "editor-maximum-dark.xml")
    checker = "scripts/acceptance/configure_check.py"
    # Its two-argument CLI calls require_polished_editor on the actual native
    # UI dump; this verifies provider identity, preview and fixed-control bounds.
    _python(app, [checker, str(xml), "now"])
    ids_file = _safe_relative(folder, "configure-ids.tsv")
    ids = {}
    for line in ids_file.read_text(encoding="utf-8").splitlines():
        parts = line.split("\t")
        require(len(parts) == 2 and parts[0] in KINDS and parts[0] not in ids
                and parts[1].isascii() and parts[1].isdigit() and int(parts[1]) > 0,
                "Invalid bound editor instance IDs")
        ids[parts[0]] = parts[1]
    require(set(ids) == set(KINDS) and len({int(value) for value in ids.values()}) == len(KINDS),
            "Incomplete bound editor instance IDs")
    before = _safe_relative(folder, "editor-instances-before.xml")
    after_cancel = _safe_relative(folder, "editor-instances-after-cancel.xml")
    after_back = _safe_relative(folder, "editor-instances-after-back.xml")
    after_save = _safe_relative(folder, "editor-instances-after-save.xml")
    for after in (after_cancel, after_back):
        _python(app, [checker, "instances", str(before), str(after)])
    _python(app, [checker, "instances", str(before), str(after_save), ids["tasks"]])
    name = "editor-maximum-dark.png"
    file = _safe_relative(folder, name)
    sha = digest(file)
    # Actual editor screenshot must cover the same complete emulator viewport as
    # its original Now Activity, and must not be just a duplicate of that image.
    dims = [initial["width"], initial["height"]]
    require(sha != initial["sha256"], f"Maximum text editor repeated its initial image: {folder.name}")
    file, width, height, sha = _png_proof(folder, name, {"pixels": dims, "sha256": sha})
    row = dict(profile=folder.name, path=name, file=file, sha256=sha, width=width,
               height=height, id="now-config-maximum-dark", kind="now", family="configure",
               fixture="showcase-system-clock-maximum-dark", renderer="AVD-Production-Configure-Activity",
               settings=None, renderMode=None, textScale="maximum", theme="dark", minute=None,
               locked=False, supplemental=True, sourceRevision=source)
    receipt = {"pngSHA256": sha, "xmlSHA256": digest(xml),
               "interactionReceiptSHA256": digest(interaction), "configureIdsSHA256": digest(ids_file),
               "instanceSnapshotsSHA256": {snap.name: digest(snap) for snap in
                                            (before, after_cancel, after_back, after_save)},
               "pixels": dims, "fontScale": 2.0, "theme": "dark"}
    return row, receipt


def _motif_editor_rows(folder: Path, source: str, initial: dict, proof: dict):
    """Three native selected-draft views, independently verified by release CI."""
    require(isinstance(proof, dict) and type(proof.get("boundInstance")) is int
            and proof["boundInstance"] > 0 and proof.get("savedMotif") == "02"
            and all(proof.get(k) is True for k in ("cancelUnchanged", "backUnchanged", "otherInstancesUnchanged"))
            and set(proof.get("captures", {})) == {"cancel", "back", "save"},
            "Incomplete real motif editor interaction proof")
    rows = []
    for operation, label in (("cancel", "Сплошной фон"), ("back", "02 · Орбита"), ("save", "02 · Орбита")):
        got = proof["captures"][operation]
        name = f"editor-motif-{operation}.png"
        require(got.get("png") == name and got.get("label") == label,
                f"Wrong real motif editor selection: {operation}")
        file, width, height, sha = _png_proof(folder, name, {
            "pixels": [initial["width"], initial["height"]], "sha256": got["sha256"]})
        rows.append(dict(profile=folder.name, path=name, file=file, sha256=sha, width=width, height=height,
                         id=f"tasks-config-motif-{operation}", kind="tasks", family="configure",
                         fixture="showcase-system-clock-motif-draft", renderer="AVD-Production-Configure-Activity",
                         settings=None, renderMode=None, textScale=None, theme=None, minute=None,
                         locked=False, supplemental=True, sourceRevision=source,
                         operation=operation, selectionLabel=label))
    require(rows[0]["sha256"] != rows[2]["sha256"], "Motif editor repeated another selected draft")
    return rows


def load_widgets(root: Path, source: str, *, app: Path | None = None, require_motif_editor=False):
    """Return exact native widget rows (incl. local file Path) and JSON receipts.

    ``root`` contains the four full successful artifact device directories.
    ``app`` is the released application's read-only checkout at ``source``.
    The caller must additionally authenticate GitHub run/artifact identities.
    """
    require(isinstance(source, str) and SHA40.fullmatch(source), "Invalid source SHA for widget evidence")
    root = _check_path(Path(root), True).resolve(strict=True)
    require({p.name for p in root.iterdir()} == set(DEVICES), "Expected exactly four native widget device directories")
    app = (Path(app) if app else Path(__file__).resolve().parents[2]).resolve(strict=True)
    git_head(app, source)
    # The verifier and its fixtures must be the exact source, not local additions.
    status = subprocess.check_output(["git", "-C", str(app), "status", "--porcelain",
                                     "--untracked-files=all", "--", "scripts/acceptance",
                                     "test/fixtures/widgets/v2"], text=True)
    require(not status.strip(), "Widget verifier checkout is modified")
    originals = {}
    for device in DEVICES:
        folder = _check_path(root / device, True)
        proof = _read_json(_check_path(folder / "manifest.json"))
        require(type(proof) is dict and proof.get("sha") == source, f"Wrong widget source in {device} receipt")
        originals[device] = proof
    plans = _load_plans(app)
    require(set(plans) == set(DEVICES), "Released source has an incomplete widget profile plan")
    independently_verified = _verify_receipt(app, root)
    rows, receipts = [], {}
    for device in DEVICES:
        output, receipt = _device_rows(root / device, source, originals[device], plans[device],
                                       independently_verified[device])
        if device in PLATFORMS["Android"]:
            initial = next(row for row in output if row["id"] == "now-config-activity")
            maximum, maximum_receipt = _maximum_editor_row(root / device, source, app, initial)
            output.append(maximum)
            receipt["supplementalCount"] += 1
            receipt["maximumDarkEditor"] = maximum_receipt
            motif = (receipt["boundHostProof"] or {}).get("motifEditor")
            if require_motif_editor or motif is not None:
                task = next(row for row in output if row["id"] == "tasks-config-activity")
                editor_rows = _motif_editor_rows(root / device, source, task, motif)
                output.extend(editor_rows)
                receipt["supplementalCount"] += len(editor_rows)
        rows.extend(output)
        receipts[device] = receipt
    git_head(app, source)
    return rows, receipts


def _order(row: dict):
    ident = row["id"]
    if ident in (f'{row["kind"]}-{row["family"]}-light', f'{row["kind"]}-{row["family"]}-dark'):
        return (0, 0 if row["theme"] == "light" else 1, ident)
    if row["fixture"] == "privateTwin":
        return (1, 0, ident)
    if "-reason-" in ident:
        return (2, 0, ident)
    if "-phase-" in ident or "-daybar-" in ident:
        return (3, row["minute"] or 0, ident)
    if "-personal-" in ident:
        return (4, 0, ident)
    if "-option-" in ident:
        return (6, 0, ident)
    if "-palette-" in ident:
        return (7, 0, ident)
    if row["textScale"] not in ("normal", None):
        return (8, 0, ident)
    return (5, 0, ident)


def _family_layout(family, grouped):
    """A shared grid for both device columns, preserving original aspect ratios."""
    columns = 3 if family in ("xlPad", "tablet", "configure") else 5
    available = DEVICE_WIDTH - BAND_PAD * 2
    tile_w = (available - TILE_GAP * (columns - 1)) / columns
    max_w = tile_w - TILE_PAD * 2
    max_h = 820 if family == "configure" else 580
    layouts = []
    max_image_height = 0.0
    for rows in grouped:
        side = []
        for row in sorted(rows, key=_order):
            w, h = row["width"], row["height"]
            scale = min(1.0, max_w / w, max_h / h)
            iw, ih = w * scale, h * scale
            side.append((row, iw, ih))
            max_image_height = max(max_image_height, ih)
        layouts.append(side)
    tile_h = TILE_LABEL_HEIGHT + max_image_height + TILE_PAD * 2
    max_rows = max((math.ceil(len(side) / columns) for side in layouts), default=0)
    band_h = BAND_HEADER + max(44.0, max_rows * tile_h + max(0, max_rows - 1) * TILE_GAP) + BAND_PAD
    return (columns, tile_w, tile_h, band_h, layouts)


def _card_look(row):
    # Transparent WidgetKit PNGs contain system-style black or white ink. Show
    # them on the corresponding contrast surface without modifying raster data.
    # The backing is explicitly an atlas presentation layer, not a widget fill.
    dark = row["theme"] == "dark" or row["renderMode"] == "accented"
    return ("#202735", "#F4F6FC", "#BFCBE1") if dark else ("#F7F9FD", "#23324A", "#42526A")


def _caption(row):
    if row["supplemental"]:
        if row.get("operation") is not None:
            op = {"cancel": "Отмена", "back": "Назад", "save": "Сохранить"}[row["operation"]]
            return f'{op} · {row["selectionLabel"]} · {row["width"]} × {row["height"]} px'
        if row["id"] == "now-config-maximum-dark":
            return f'Редактор · тёмная · 200% · {row["width"]} × {row["height"]} px'
        return f'Системный редактор · {row["width"]} × {row["height"]} px'
    theme = THEMES[row["theme"]]
    scale = SCALES[row["textScale"]]
    palette = row["settings"]["color"]
    if "-palette-" in row["id"]:
        return f'Палитра {palette} · {row["width"]} × {row["height"]} px'
    if "-timer-" in row["id"] and row.get("actualReading") is not None:
        return f'{theme} · {scale} · {row["actualReading"]} · {row["width"]} × {row["height"]} px'
    if "-motif-" in row["id"] and row.get("actualMotif") is not None:
        motif = "Сплошной" if row["actualMotif"] == "solid" else "Узор " + row["actualMotif"]
        return f'{theme} · {motif} · {row["width"]} × {row["height"]} px'
    return f'{theme} · {scale} · {row["width"]} × {row["height"]} px'


def build_current_widget_pages(rows: list[dict], key: str, created_at: str, *, tag: str, source: str):
    """Prepare record mappings only; the current-only builder owns all output writes."""
    require(isinstance(source, str) and SHA40.fullmatch(source), "Invalid exact widget source")
    require(isinstance(tag, str) and re.fullmatch(r"v\d+\.\d+\.\d+(?:-beta\.\d+|\.a\d+)?", tag),
            "Explicit current-release tag required")
    require(isinstance(key, str) and SHA64.fullmatch(key), "Invalid Penpot release key for widgets")
    require(rows and {(r["profile"], r["kind"]) for r in rows} ==
            {(device, kind) for device in DEVICES for kind in KINDS}, "Incomplete widget page inventory")
    require(len({(r["profile"], r["path"]) for r in rows}) == len(rows), "Duplicate widget image path")
    require(len({(r["profile"], r["id"]) for r in rows}) == len(rows), "Duplicate widget image identity")
    revisions = {r["sourceRevision"] for r in rows}
    require(revisions == {source}, "Wrong widget page revision")
    revision = next(iter(revisions))
    by_group = defaultdict(list)
    for row in rows:
        profile = row["profile"]
        os_name = "iOS" if profile in PLATFORMS["iOS"] else "Android"
        require(row["family"] in FAMILIES[os_name], f'Unknown {os_name} widget family: {row["family"]}')
        require(type(row["width"]) is int and row["width"] > 0 and type(row["height"]) is int
                and row["height"] > 0 and SHA64.fullmatch(row["sha256"]), "Invalid widget image geometry or hash")
        by_group[(profile, row["kind"], row["family"])].append(row)
    version = tag.removeprefix("v")
    beta = version.rsplit("-", 1)[-1]
    pages, all_shapes, images, media, objects = [], {}, [], {}, {}
    for index, (os_name, devices) in enumerate(PLATFORMS.items(), 1):
        pg = uid(key, "page", "widgets", os_name)
        page_name = f"{beta}  {index:02d} · {os_name} · Виджеты"
        pages.append(dict(id=pg, name=page_name, index=index))
        shapes = {ROOT: frame(ROOT, pg, ROOT, ROOT, "Root Frame", 0, 0, .01, .01, color="#FFFFFF")}
        all_shapes[pg] = shapes

        def add_frame(parent, suffix, title, x, y, w, h, color, radius=0):
            sid = uid(key, pg, parent, suffix)
            require(sid not in shapes, "Duplicate widget frame ID")
            node = frame(sid, pg, parent, parent, title, x, y, w, h, color=color)
            if radius:
                node.update({name: radius for name in ("r1", "r2", "r3", "r4")})
            shapes[sid] = node
            shapes[parent]["shapes"].append(sid)
            return sid

        def add_label(parent, suffix, text, x, y, w, h, size=20, weight=500, color="#26334F"):
            sid = uid(key, pg, parent, suffix)
            require(sid not in shapes, "Duplicate widget label ID")
            shapes[sid] = label(sid, pg, parent, text, x, y, w, h, text, size=size, weight=weight, color=color)
            shapes[parent]["shapes"].append(sid)
            return sid

        x = PAGE_MARGIN
        y = PAGE_MARGIN
        platform_rows = [r for r in rows if r["profile"] in devices]
        count = len(platform_rows)
        config_count = sum(r["supplemental"] for r in platform_rows)
        header = add_frame(ROOT, "cover", f"{os_name} · полный каталог", x, y, PANEL_WIDTH, 250, "#253550", 24)
        add_label(header, "title", f"Виджеты {os_name}", x+40, y+28, PANEL_WIDTH-80, 68,
                  48, 700, "#FFFFFF")
        renderer = ("SwiftUI ImageRenderer · iPhone и iPad" if os_name == "iOS" else
                    "RemoteViews в Android Emulator · Pixel 6 и Pixel Tablet")
        extra = f" · {config_count} снимков Configure Activity" if config_count else ""
        add_label(header, "descriptor", f"Journal {version}  ·  7 типов  ·  {count - config_count} проверенных рендеров{extra}  ·  {renderer}",
                  x+40, y+102, PANEL_WIDTH-80, 42, 25, 500, "#E7EDF8")
        add_label(header, "revision", f"Ревизия {revision}  ·  Синтетические данные, не физические устройства и не системный лаунчер.",
                  x+40, y+150, PANEL_WIDTH-80, 36, 21, 400, "#CED9F0")
        add_label(header, "legend", "Тип → семейство → устройство → состояние. Исходные PNG сохранены; фон каталога только для читаемости прозрачных системных фрагментов.",
                  x+40, y+197, PANEL_WIDTH-80, 34, 20, 400, "#CED9F0")
        y += 250 + 36
        for kind_index, kind in enumerate(KINDS, 1):
            bands = []
            for family in FAMILIES[os_name]:
                grouped = [by_group[(device, kind, family)] for device in devices]
                if any(grouped):
                    bands.append((family, _family_layout(family, grouped)))
            require(bands, f"Missing widget sections for {os_name}/{kind}")
            total_bands_h = sum(layout[3] for _, layout in bands) + (len(bands)-1) * TILE_GAP
            section_h = 146 + total_bands_h + SECTION_PAD
            section = add_frame(ROOT, f"kind-{kind}", f"{kind_index:02d} · {KIND_LABELS[kind]}",
                                x, y, PANEL_WIDTH, section_h, "#EBEFF7", 24)
            n = sum(len(by_group[(device, kind, family)]) for device in devices for family, _ in bands)
            add_label(section, "title", f"{kind_index:02d}  {KIND_LABELS[kind]}  ·  {n} кадров", x+SECTION_PAD, y+22,
                      PANEL_WIDTH-2*SECTION_PAD, 56, 38, 700)
            for side, device in enumerate(devices):
                dx = x + SECTION_PAD + side * (DEVICE_WIDTH + DEVICE_GAP)
                add_label(section, f"device-{device}", DEVICE_LABELS[device], dx, y+91,
                          DEVICE_WIDTH, 40, 25, 700, "#42526A")
            band_y = y + 146
            for family, (cols, tile_w, tile_h, band_h, layouts) in bands:
                for side, (device, placed) in enumerate(zip(devices, layouts)):
                    dx = x + SECTION_PAD + side * (DEVICE_WIDTH + DEVICE_GAP)
                    band_name = f"{FAMILY_LABELS[family]}  ·  {len(placed)} кадров"
                    band = add_frame(section, f"{device}-{family}", f"{device} · {family}",
                                     dx, band_y, DEVICE_WIDTH, band_h, "#FFFFFF", 16)
                    add_label(band, "family", band_name, dx+BAND_PAD, band_y+14,
                              DEVICE_WIDTH-2*BAND_PAD, 34, 22, 700)
                    if not placed:
                        add_label(band, "not-supported", "Семейство не предусмотрено для этого профиля.",
                                  dx+BAND_PAD, band_y+BAND_HEADER, DEVICE_WIDTH-2*BAND_PAD, 36, 18, 400)
                    for pos, (row, iw, ih) in enumerate(placed):
                        tx = dx + BAND_PAD + (pos % cols) * (tile_w + TILE_GAP)
                        ty = band_y + BAND_HEADER + (pos // cols) * (tile_h + TILE_GAP)
                        bg, ink, muted = _card_look(row)
                        tile = add_frame(band, row["id"], row["id"], tx, ty, tile_w, tile_h, bg, 10)
                        add_label(tile, "case", row["id"], tx+TILE_PAD, ty+7, tile_w-2*TILE_PAD, 44, 18, 700, ink)
                        add_label(tile, "details", _caption(row), tx+TILE_PAD, ty+50,
                                  tile_w-2*TILE_PAD, 30, 15, 400, muted)
                        bx = tx + (tile_w - iw) / 2
                        by = ty + TILE_LABEL_HEIGHT + TILE_PAD
                        file = _check_path(Path(row["file"]))
                        sha = row["sha256"]
                        require(digest(file) == sha, f'Widget PNG changed before atlas assembly: {device}/{row["path"]}')
                        dims = (row["width"], row["height"])
                        mid = uid(key, "media", device, row["path"])
                        oid = uid(key, "blob", sha)
                        sid = uid(key, pg, "image", device, row["path"])
                        image_name = f'{beta.replace(".", "")}-{device}-{row["id"]}.png'
                        require(mid not in media and sid not in shapes, "Duplicate widget media or shape ID")
                        shapes[sid] = image_shape(sid, pg, tile, image_name, bx, by, iw, ih, mid, dims)
                        shapes[tile]["shapes"].append(sid)
                        media[mid] = dict(id=mid, width=dims[0], height=dims[1], name=image_name, mtype="image/png",
                                          mediaId=oid, isLocal=True, createdAt=created_at)
                        require(oid not in objects or objects[oid][1] == sha, "Widget object ID collision")
                        objects.setdefault(oid, (file, sha))
                        images.append({k: v for k, v in row.items() if k != "file"} | {
                            "section": KIND_LABELS[kind], "scene": row["id"], "pageId": pg,
                            "frameId": tile, "imageId": sid, "mediaId": mid, "objectId": oid,
                            "x": bx, "y": by, "frameWidth": iw, "frameHeight": ih})
                band_y += band_h + TILE_GAP
            y += section_h + 36
    expected = {(r["profile"], r["path"], r["sha256"]) for r in rows}
    actual = {(r["profile"], r["path"], r["sha256"]) for r in images}
    require(expected == actual and len(images) == len(rows) == len(media), "Incomplete widget atlas coverage")
    return pages, all_shapes, images, media, objects
