"""Cross-check the real atlas builder and its independent publication gate.

All files made by this test are tiny synthetic fixtures. Only the external
profile verification seams are substituted. The widget and app layout builder,
ZIP serialization, independent archive gate, and image bindings are real.
No test fixture can be used as evidence for a native release.
"""
import contextlib
import hashlib
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import uuid
import zipfile

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts/project"))
import append_beta25 as builder
import penpot_beta25_gate as gate
from append_beta23 import encode
from PIL import Image, ImageDraw


KINDS = ("now", "schedule", "tasks", "grades", "absences", "week", "actions")


def sample_png(path, dims, seed):
    """High contrast, small fixture with repeatable bytes and dimensions."""
    path.parent.mkdir(parents=True, exist_ok=True)
    im = Image.new("RGB", dims, (seed % 256, 200, 80))
    ImageDraw.Draw(im).rectangle((1, 1, dims[0] // 2, dims[1] // 2), fill="black")
    im.save(path)
    return hashlib.sha256(path.read_bytes()).hexdigest()


class PenpotBeta25IntegrationTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.base = self.root / "beta22.penpot"
        self.out = self.root / "out"
        self.out.mkdir()
        self.target = self.out / (gate.NEW + ".penpot")
        self.capture_json = self.out / (gate.NEW + "-captures.json")
        self.originals = self.root / "originals"
        self.widgets = self.root / "widgets"
        self.file_id = str(uuid.uuid4())
        self.prefix = f"files/{self.file_id}/"
        self.meta = self.prefix.removesuffix("/") + ".json"
        metadata = dict(id=self.file_id, name="Synthetic beta.22 fixture", features=["fdata/shape-data-type"])
        self.old_pages = []
        with zipfile.ZipFile(self.base, "w") as archive:
            archive.writestr("manifest.json", encode(dict(type="penpot/export-files", version=1, files=[metadata])))
            archive.writestr(self.meta, encode(metadata))
            for idx in range(57):
                pg = str(uuid.uuid4())
                name = self.prefix + "pages/" + pg + ".json"
                self.old_pages.append(name)
                archive.writestr(name, encode(dict(id=pg, name=f"Archive {idx}", index=idx, notes=f"retain {idx}")))
                archive.writestr(self.prefix+"pages/"+pg+"/"+builder.ROOT+".json", encode(dict(id=builder.ROOT, shapes=[])))
            archive.writestr("objects/archive.bin", b"Retain these historical object bytes.")
        self.base_sha = builder.digest(self.base)
        self.identity = dict(tag=builder.TAG, source=builder.SOURCE_SHA, recipe="b"*40, releaseKey="c"*64)

        self.captures, self.app_proofs, self.app_rows = {}, {}, {}
        for profile in builder.PROFILES:
            dims = (12, 24) if profile in ("portrait", "android") else (24, 12)
            scenes = ("home-default", "schedule", "absences", "tasks", "settings", "welcome-1") if profile in ("portrait", "android") else ("home", "schedule")
            files = {}
            for i, scene in enumerate(scenes):
                for j, mode in enumerate(builder.MODES):
                    rel = f"{mode}/{scene}.png"
                    path = self.originals / gate.DIRS[profile] / rel
                    d = sample_png(path, dims, i*20+j+11)
                    files[rel] = (path, d)
                    self.app_rows[(profile, rel)] = (d, *dims)
            self.captures[profile] = (dict(model="Synthetic fixture", environment="Not native evidence"), dims, files)
            self.app_proofs[profile] = dict(sceneCount=len(files), directory=gate.DIRS[profile])

        self.widget_rows, self.widget_proofs, self.expected_widgets = [], {}, {}
        self.make_widget_fixtures()
        self.plan = self.root / "plan.json"
        gate.dump(self.plan, {"publication": {"sourceRevision": builder.SOURCE_SHA, "tag": builder.TAG},
                              "release": {"recipe": self.identity["recipe"], "key": self.identity["releaseKey"]}})
        self.stack = contextlib.ExitStack()
        self.addCleanup(self.stack.close)
        for name, value in (("BASE", self.base), ("BASE_SIZE", self.base.stat().st_size), ("BASE_SHA", self.base_sha)):
            self.stack.enter_context(patch.object(gate, name, value))
        self.verified_app = self.stack.enter_context(patch.object(gate, "original_inventory",
            return_value=(self.app_rows, self.app_proofs)))
        self.verified_widgets = self.stack.enter_context(patch.object(gate, "widget_inventory",
            return_value=(self.expected_widgets, self.widget_proofs)))

    def make_widget_fixtures(self):
        for profile in builder.WIDGET_DEVICES:
            count = 0
            is_apple = profile in ("iPhone", "iPad")
            for kind_index, kind in enumerate(KINDS):
                for mode in ("light", "dark"):
                    family = "medium" if is_apple else "4x2"
                    image_id = f"{kind}-{family}-{mode}"
                    rel = image_id + ".png"
                    path = self.widgets / profile / rel
                    dims = (12,24)  # Deliberately shares app geometry and some content.
                    d = sample_png(path, dims, 11 + 20*kind_index + (mode == "dark"))
                    row = self.widget_fixture_row(profile, kind, family, image_id, rel, path,
                        dims, d, "SwiftUI-ImageRenderer" if is_apple else "RemoteViews-applied", mode)
                    self.widget_rows.append(row)
                    self.expected_widgets[(profile, rel)] = (d, *dims)
                    count += 1
                if not is_apple:
                    image_id = f"{kind}-config-activity"
                    rel = f"configure/{kind}.png"
                    path = self.widgets / profile / rel
                    dims = (20, 32)
                    d = sample_png(path, dims, 101+kind_index)
                    self.widget_rows.append(self.widget_fixture_row(profile, kind, "configure", image_id, rel,
                        path, dims, d, "AVD-Production-Configure-Activity", "dark", supplemental=True))
                    self.expected_widgets[(profile, rel)] = (d, *dims)
                    count += 1
            self.widget_proofs[profile] = dict(captureCount=count, sha=builder.SOURCE_SHA)

    @staticmethod
    def widget_fixture_row(profile, kind, family, image_id, rel, path, dims, sha, renderer, mode, supplemental=False):
        # Both dimensions, relative identity, file location and provenance
        # are explicit independent inputs to the real layout builder.
        return dict(profile=profile, kind=kind, family=family, id=image_id, path=rel, file=path,
                    sourceRevision=builder.SOURCE_SHA, width=dims[0], height=dims[1], sha256=sha,
                    fixture="showcase-system-clock" if supplemental else "showcase",
                    settings=None if supplemental else {"color":"default"},
                    renderMode=None if supplemental else "fullColor", theme=None if supplemental else mode, minute=0, locked=False,
                    textScale=None if supplemental else "normal", renderer=renderer, supplemental=supplemental)

    def build(self):
        return builder.append(self.base, self.target, self.capture_json,
            self.captures, self.app_proofs, self.identity, widget_rows=self.widget_rows,
            widget_receipts=self.widget_proofs, expected_sha=self.base_sha)

    def verify(self):
        with contextlib.redirect_stdout(io.StringIO()):
            return gate.verify(self.plan, self.out, self.originals, self.widgets, self.root, self.root)

    def rewrite_archive(self, transform):
        replaced = self.target.with_suffix(".rewrite")
        with zipfile.ZipFile(self.target) as before, zipfile.ZipFile(replaced, "w") as after:
            for info in before.infolist():
                value = transform(info.filename, before.read(info))
                if value is not None:
                    after.writestr(info, value)
        replaced.replace(self.target)
        # Re-seal the superficial manifest checksum: archive semantics must
        # still reject the underlying mutation, not just detect stale hash.
        self.edit_manifest(lambda m: m.update(outputSHA256=builder.digest(self.target),
                                             outputBytes=self.target.stat().st_size))

    def edit_manifest(self, change):
        manifest = json.loads(self.capture_json.read_text())
        change(manifest)
        gate.dump(self.capture_json, manifest)

    def test_roundtrip_real_layout_and_gate(self):
        result = self.build()
        self.verify()
        summary = json.loads((self.out / (gate.NEW+"-release.json")).read_text())
        self.assertEqual(summary["pages"], 76)
        self.assertEqual(summary["originalFrames"], len(self.app_rows))
        self.assertEqual(summary["widgetFrames"], len(self.expected_widgets))
        self.assertEqual([pg["profile"] for pg in result["pages"][:3]],
                         ["index", "widget-ios", "widget-android"])
        self.assertEqual([pg["index"] for pg in result["pages"]], list(range(19)))
        self.assertLess(result["newObjectCount"], result["newMediaCount"], "duplicate originals should share blobs")
        self.assertEqual(result["newMediaCount"], len(self.app_rows)+len(self.expected_widgets))
        with zipfile.ZipFile(self.base) as before, zipfile.ZipFile(self.target) as after:
            for name in before.namelist():
                if name in self.old_pages:
                    old = json.loads(before.read(name))
                    old["index"] += 19
                    self.assertEqual(old, json.loads(after.read(name)))
                elif name not in ("manifest.json", self.meta):
                    self.assertEqual(before.read(name), after.read(name))
        self.assertEqual(builder.digest(self.base), self.base_sha)
        self.verified_app.assert_called_once()
        self.verified_widgets.assert_called_once()

    def test_historical_page_order_tamper_rejected_even_with_resealed_hash(self):
        self.build()
        def tamper(name, value):
            if name == self.old_pages[0]:
                data = json.loads(value)
                data["index"] = 0
                return encode(data)
            return value
        self.rewrite_archive(tamper)
        with self.assertRaisesRegex(ValueError, "Historical page changed"):
            self.verify()

    def test_missing_raster_record_rejected(self):
        manifest = self.build()
        png = f"objects/{manifest['images'][0]['objectId']}.png"
        self.rewrite_archive(lambda name,value: None if name == png else value)
        with self.assertRaisesRegex(ValueError, "Missing image media/object|Original PNG|record"):
            self.verify()

    def test_manifest_duplicate_or_missing_capture_rejected(self):
        self.build()
        self.edit_manifest(lambda m: m["images"].__setitem__(1,m["images"][0]))
        with self.assertRaisesRegex(ValueError, "Capture manifest missing, duplicating"):
            self.verify()

    def test_archive_origin_pixel_tamper_rejected(self):
        manifest = self.build()
        target = f"objects/{manifest['images'][0]['objectId']}.png"
        def tamper(name, value):
            return value[:-1]+bytes([value[-1]^1]) if name == target else value
        self.rewrite_archive(tamper)
        with self.assertRaisesRegex(ValueError, "Original PNG bytes changed"):
            self.verify()

    def test_destination_files_must_not_be_replaced(self):
        self.build()
        before = self.target.read_bytes()
        with self.assertRaisesRegex(ValueError, "Destinations must be new"):
            self.build()
        self.assertEqual(before, self.target.read_bytes())


if __name__ == "__main__":
    unittest.main()
