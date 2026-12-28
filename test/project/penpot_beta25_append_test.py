"""Offline app atlas assembly checks; fixture PNGs are not native evidence."""

import hashlib
import json
from pathlib import Path
import struct
import sys
import tempfile
import types
import unittest
from unittest.mock import patch
import uuid
import zipfile
import zlib

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts" / "project"))
import append_beta25 as app
from append_beta23 import encode


def png(w, h, value):
    def chunk(name, data):
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data) & 0xFFFFFFFF)
    return (
        bytes.fromhex("89504e470d0a1a0a")
        + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress((b"\x00" + bytes((value, 60, 190)) * w) * h))
        + chunk(b"IEND", b"")
    )


def widget_pages(rows, key, created_at):
    """Minimal synthetic two-page module for testing the app merge contract."""
    pages, shapes, images, media, objects = [], {}, [], {}, {}
    for index, devices in ((1, ("iPhone", "iPad")), (2, ("pixel_6", "pixel_tablet"))):
        pg = app.uid(key, "fixture-widget", str(index))
        pages.append(dict(id=pg, name=f"beta.25 synthetic widgets {index}", index=index))
        root = app.frame(app.ROOT, pg, app.ROOT, app.ROOT, "Synthetic root", 0, 0, 0.01, 0.01)
        local = shapes[pg] = {app.ROOT: root}
        for n, row in enumerate(r for r in rows if r["profile"] in devices):
            # A top-level frame holds the unscaled original, allowing geometry
            # and hierarchy checks to exercise exactly the same shape helpers.
            profile, path, sha = (row[k] for k in ("profile", "path", "sha256"))
            w, h = (row[k] for k in ("width", "height"))
            x, y = 12 + n * 100, 12
            fid = app.uid(key, pg, path, profile, "f")
            mid = app.uid(key, "media", profile, path)
            oid = app.uid(key, "blob", sha)
            iid = app.uid(key, pg, path, profile, "image")
            parent = local[fid] = app.frame(fid, pg, app.ROOT, app.ROOT, profile, x, y, w + 4, h + 4)
            root["shapes"].append(fid)
            local[iid] = app.image_shape(iid, pg, fid, path, x + 2, y + 2, w, h, mid, (w, h))
            parent["shapes"].append(iid)
            media[mid] = dict(id=mid, width=w, height=h, name=path, mtype="image/png",
                              mediaId=oid, isLocal=True, createdAt=created_at)
            objects[oid] = (row["fixturePath"], sha)
            images.append(dict(profile=profile, path=path, sha256=sha, width=w, height=h,
                               pageId=pg, frameId=fid, imageId=iid, mediaId=mid, objectId=oid,
                               x=x+2, y=y+2, frameWidth=w, frameHeight=h))
    return pages, shapes, images, media, objects


class TestBeta25Append(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.base = self.root / "base.penpot"
        self.output = self.root / "current.penpot"
        self.manifest = self.root / "current.json"
        fid = str(uuid.uuid4())
        self.prefix = f"files/{fid}/"
        self.filemeta = f"files/{fid}.json"
        self.identity = dict(tag=app.TAG, source=app.SOURCE_SHA, recipe="b"*40, releaseKey="c"*64)
        metadata = dict(id=fid, name="Synthetic beta.22", features=["fdata/shape-data-type"])
        self.old_pages = []
        with zipfile.ZipFile(self.base, "w") as archive:
            archive.writestr("manifest.json", encode(dict(type="penpot/export-files", version=1, files=[metadata])))
            archive.writestr(self.filemeta, encode(metadata))
            for idx in range(2):
                pg = str(uuid.uuid4())
                name = self.prefix + "pages/" + pg + ".json"
                self.old_pages.append(name)
                archive.writestr(name, encode(dict(id=pg, name=f"Archive {idx}", index=idx)))
                archive.writestr(self.prefix+"pages/"+pg+"/"+app.ROOT+".json", encode(dict(id=app.ROOT, shapes=[])))
            archive.writestr("objects/archive.bin", b"old archive preserved")
        self.base_sha = app.digest(self.base)
        self.captures, self.receipts = {}, {}
        for profile in app.PROFILES:
            dims = (12, 24) if profile in ("portrait", "android") else (24, 12)
            scenes = ("home-default", "schedule", "absences", "tasks", "settings", "welcome-1") if profile in ("portrait", "android") else ("home", "schedule")
            files = {}
            for i, scene in enumerate(scenes):
                for j, mode in enumerate(app.MODES):
                    path = self.root / f"{profile}-{scene}-{mode}.png"
                    path.write_bytes(png(*dims, (i+1)*20+j*4))
                    files[f"{mode}/{scene}.png"] = (path, app.digest(path))
            self.captures[profile] = (dict(model="SYNTHETIC", environment="NOT native evidence"), dims, files)
            self.receipts[profile] = dict(sceneCount=len(files))
        self.widget_rows, self.widget_receipts = [], {}
        for profile in app.WIDGET_DEVICES:
            # One content-identical 12x24 PNG overlaps an app capture, and
            # all four device originals intentionally dedupe to that blob.
            path = self.root / f"{profile}-fixture.png"
            path.write_bytes(png(12, 24, 20))
            self.widget_rows.append(dict(profile=profile, path="fixture.png", sha256=app.digest(path),
                                         width=12, height=24, fixturePath=path))
            self.widget_receipts[profile] = dict(captureCount=1, sha=app.SOURCE_SHA)
        self.widget_module = types.ModuleType("penpot_beta25_widgets")
        self.widget_module.build_widget_pages = widget_pages
        patcher = patch.dict(sys.modules, {"penpot_beta25_widgets": self.widget_module})
        patcher.start()
        self.addCleanup(patcher.stop)

    def run_append(self):
        return app.append(self.base, self.output, self.manifest, self.captures, self.receipts,
                          self.identity, widget_rows=self.widget_rows, widget_receipts=self.widget_receipts,
                          expected_sha=self.base_sha)

    def test_exact_history_and_current_pages(self):
        result = self.run_append()
        self.assertEqual(result["nativeImageCount"], 40)
        self.assertEqual(result["widgetImageCount"], 4)
        self.assertEqual(result["newMediaCount"], 44)
        self.assertEqual(result["newPages"], 19)
        self.assertEqual(result["outputSHA256"], app.digest(self.output))
        self.assertEqual(result, json.loads(self.manifest.read_text()))
        self.assertEqual([p["index"] for p in result["pages"]], list(range(19)))
        self.assertEqual([p["profile"] for p in result["pages"][:3]], ["index", "widget-ios", "widget-android"])
        self.assertEqual(len(result["images"]), 44)
        self.assertLess(result["newObjectCount"], result["newMediaCount"])
        with zipfile.ZipFile(self.base) as before, zipfile.ZipFile(self.output) as after:
            for n in before.namelist():
                if n in self.old_pages:
                    old = json.loads(before.read(n))
                    old["index"] += app.CURRENT_PAGES
                    self.assertEqual(old, json.loads(after.read(n)))
                elif n not in ("manifest.json", self.filemeta):
                    self.assertEqual(after.read(n), before.read(n))
            for row in result["images"]:
                self.assertEqual(hashlib.sha256(after.read(f'objects/{row["objectId"]}.png')).hexdigest(), row["sha256"])
            self.assertIsNone(after.testzip())
        self.assertEqual(app.digest(self.base), self.base_sha)
        with self.assertRaisesRegex(ValueError, "Destinations must be new"):
            self.run_append()

    def test_app_capture_tamper_no_output(self):
        self.captures["portrait"][2]["light/home-default.png"][0].write_bytes(b"tamper")
        with self.assertRaisesRegex(ValueError, "Capture changed"):
            self.run_append()
        self.assertFalse(self.output.exists())
        self.assertFalse(self.manifest.exists())

    def test_widget_mapping_changes_original_rejected(self):
        original = self.widget_module.build_widget_pages
        def tampered(rows, key, created_at):
            result = original(rows, key, created_at)
            result[2][0]["path"] = "changed.png"
            return result
        self.widget_module.build_widget_pages = tampered
        with self.assertRaisesRegex(ValueError, "originals changed"):
            self.run_append()
        self.assertFalse(self.output.exists())

    def test_widget_missing_device_rejected(self):
        self.widget_rows.pop()
        with self.assertRaisesRegex(ValueError, "missing native devices"):
            self.run_append()

    def test_widget_tamper_rejected_without_app_dedupe(self):
        row = self.widget_rows[0]
        row["fixturePath"].write_bytes(png(12, 24, 241))
        row["sha256"] = app.digest(row["fixturePath"])
        row["fixturePath"].write_bytes(png(12, 24, 242))
        with self.assertRaisesRegex(ValueError, "Original object changed"):
            self.run_append()
        self.assertFalse(self.output.exists())

    def test_missing_app_theme_rejected(self):
        del self.captures["portrait"][2]["dark/home-default.png"]
        with self.assertRaisesRegex(ValueError, "Unpaired"):
            self.run_append()

    def test_wrong_release_identity_rejected_before_io(self):
        with patch.object(app, "git_head") as git:
            with self.assertRaisesRegex(ValueError, "Invalid beta.25 exact identity"):
                app.verified_inputs(self.root, self.root, self.root, app.TAG, "a"*40, "b"*40, "c"*64)
            git.assert_not_called()

    def test_full_verifier_wired(self):
        with patch.object(app, "git_head") as git, patch.object(app.importlib, "import_module") as load:
            capture = load.return_value
            capture.__file__ = str(self.root / "scripts/screenshots/app_capture.py")
            capture.identity.return_value = {"tag": app.TAG}
            capture.complete.side_effect = ValueError("native receipt invalid")
            with self.assertRaisesRegex(ValueError, "native receipt invalid"):
                app.verified_inputs(self.root, self.root, self.root, app.TAG, app.SOURCE_SHA, "b"*40, "c"*64)
            self.assertEqual(git.call_count, 2)
            capture.complete.assert_called_once_with(self.root, self.root, {"tag": app.TAG}, list(app.PROFILES))


if __name__ == "__main__":
    unittest.main()
