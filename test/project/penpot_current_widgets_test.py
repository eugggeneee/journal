"""Synthetic unit checks for widget atlas import; fixtures are not native evidence."""
from __future__ import annotations

from copy import deepcopy
import json
import math
from pathlib import Path
import random
import sys
import tempfile
import unittest
from unittest.mock import patch

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts" / "project"))
import penpot_current_widgets as w

SOURCE = "a" * 40
KEY = "b" * 64
STAMP = "2026-12-28T00:00:00Z"


def specimen(path, size=(90, 60)):
    path.parent.mkdir(parents=True, exist_ok=True)
    im = Image.new("RGBA", size, (0, 0, 0, 0))
    ImageDraw.Draw(im).rectangle((size[0]//3, 5, size[0]//2, 20), fill="#26334F")
    im.save(path)
    return path


class WidgetReceiptTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.folder = self.root / "iPhone"
        self.folder.mkdir()
        self.case = dict(id="now-small-light", kind="now", family="small", case="showcase",
                         options={"color": "dark"}, mode="full", textScale="normal", theme="light",
                         minute=510, locked=False)
        self.image = specimen(self.folder / (self.case["id"] + ".png"))
        self.record = dict(id=self.case["id"], kind="now", family="small", fixture="showcase",
                           settings=self.case["options"], renderMode="full", textScale="normal",
                           renderer="SwiftUI-ImageRenderer", pixels=[90, 60], sha256=w.digest(self.image))
        self.proof = dict(sha=SOURCE, device="Synthetic only", captureType="SwiftUI-ImageRenderer",
                          captures=[self.record], supplemental=[], notTestedHere=["physical device"],
                          boundHostProof=None, dayBarMeasurements=1, reportedTextFallbacks={})
        self.raw_rows = [{"id": self.case["id"]}]
        self.write_manifest()
        self.addCleanup(self.temp.cleanup)

    def write_manifest(self):
        (self.folder / "manifest.json").write_text(json.dumps(self.proof))
        (self.folder / "rows.json").write_text(json.dumps(self.raw_rows))

    def receipt(self, proof=None, cases=None, regenerated=None):
        return w._device_rows(self.folder, SOURCE, self.proof if proof is None else proof,
                              [self.case] if cases is None else cases,
                              deepcopy(self.proof) if regenerated is None else regenerated)

    def test_exact_row_and_receipt(self):
        rows, proof = self.receipt()
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["file"], self.image)
        self.assertEqual(rows[0]["path"], self.image.name)
        self.assertEqual(rows[0]["sourceRevision"], SOURCE)
        self.assertEqual(proof["manifestSHA256"], w.digest(self.folder / "manifest.json"))
        self.assertEqual(proof["captureCount"], 1)

    def test_verified_boundary_aliases_and_caption_use_native_values(self):
        fields = {"actualMotif": "02", "actualReading": "1:40", "actualUnit": "ч:мин",
                  "actualCache": "fresh", "actualDeviceDate": "2026-12-28",
                  "actualLessonRows": 4, "actualRail": False}
        self.record.update({expected: fields[actual] for expected, actual in w._NATIVE_BOUNDARIES})
        # Bounded counts can coexist with independently verified exact counts.
        self.record["actualLessonRows"] = 4
        font = {"checked": 6, "countdown": True}
        self.record["nativeTypography"] = font
        self.raw_rows[0].update(fields, nativeTypography=font)
        self.proof["nativeActivityBoundaryProof"] = {"assertions": 57}
        self.write_manifest()
        rows, proof = self.receipt()
        self.assertEqual({key: rows[0][key] for key in fields}, fields)
        self.assertEqual(rows[0]["nativeTypography"], font)
        self.assertEqual(proof["nativeActivityBoundaryProof"], {"assertions": 57})
        self.assertIn("Узор 02", w._caption(rows[0] | {"id": "now-motif-02"}))
        self.assertIn("1:40", w._caption(rows[0] | {"id": "now-small-timer-1h40"}))
        self.assertIn("Сплошной", w._caption(rows[0] | {"id": "now-motif-solid", "actualMotif": "solid"}))

    def test_unverified_raw_fields_are_not_labeled(self):
        self.raw_rows[0].update(actualReading="1:40", actualMotif="02",
                                actualRail=True, actualLessonRows=4)
        self.write_manifest()
        row = self.receipt()[0][0]
        self.assertFalse(any(key in row for key in self.raw_rows[0] if key != "id"))

    def test_native_boundaries_reject_missing_wrong_type_or_value(self):
        self.record["expectedLessonRows"] = 1
        for raw in ({}, {"actualLessonRows": True}, {"actualLessonRows": 2}):
            with self.subTest(raw=raw):
                self.raw_rows[0] = {"id": self.case["id"], **raw}
                self.write_manifest()
                with self.assertRaisesRegex(ValueError, "Native measurement differs"):
                    self.receipt()
        self.record["actualLessonRows"] = 2
        self.raw_rows[0] = {"id": self.case["id"], "actualLessonRows": 1}
        self.write_manifest()
        with self.assertRaisesRegex(ValueError, "Native measurement differs"):
            self.receipt()

    def test_native_raw_ledger_must_match_complete_unique_matrix(self):
        for raw in ([], [{"id": "different"}], self.raw_rows * 2):
            with self.subTest(raw=raw):
                self.raw_rows = raw
                self.write_manifest()
                with self.assertRaisesRegex(ValueError, "Incomplete native widget ledger|Duplicate"):
                    self.receipt()

    def test_wrong_revision_rejected(self):
        self.proof["sha"] = "c" * 40
        with self.assertRaisesRegex(ValueError, "source/renderer mismatch"):
            self.receipt()

    def test_independent_receipt_must_match(self):
        regenerated = deepcopy(self.proof)
        regenerated["captures"][0]["pixels"] = [1, 2]
        with self.assertRaisesRegex(ValueError, "independent verification"):
            self.receipt(regenerated=regenerated)

    def test_missing_case_and_duplicate_case_rejected(self):
        with self.assertRaisesRegex(ValueError, "Incomplete native widget matrix"):
            self.receipt(cases=[])
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            self.receipt(cases=[self.case, self.case])

    def test_wrong_option_or_family_rejected(self):
        self.record["family"] = "medium"
        self.write_manifest()
        with self.assertRaisesRegex(ValueError, "metadata mismatch"):
            self.receipt()

    def test_png_tamper_and_invalid_dimensions_rejected(self):
        self.record["sha256"] = "d" * 64
        with self.assertRaisesRegex(ValueError, "PNG SHA mismatch"):
            self.receipt()
        self.record["sha256"] = w.digest(self.image)
        self.record["pixels"] = [90, 61]
        with self.assertRaisesRegex(ValueError, "PNG size"):
            self.receipt()

    def test_android_config_requires_all_seven_and_exact_paths(self):
        self.folder = self.root / "pixel_6"
        self.folder.mkdir()
        self.record["renderer"] = self.proof["captureType"] = "RemoteViews-applied"
        self.image = specimen(self.folder / (self.case["id"] + ".png"))
        self.record["sha256"] = w.digest(self.image)
        for kind in w.KINDS:
            file = specimen(self.folder / "configure" / (kind + ".png"))
            self.proof["supplemental"].append(dict(id=kind + "-config-activity", kind=kind,
                family="configure", png=f"configure/{kind}.png", fixture="showcase-system-clock",
                pixels=[90, 60], sha256=w.digest(file), renderer="AVD-Production-Configure-Activity"))
        self.write_manifest()
        rows, receipt = self.receipt()
        self.assertEqual(len(rows), 8)
        self.assertEqual(receipt["supplementalCount"], 7)
        self.assertTrue(all(r["renderer"] == "AVD-Production-Configure-Activity" for r in rows[1:]))
        item = self.proof["supplemental"].pop()
        with self.assertRaisesRegex(ValueError, "Incomplete configuration Activities"):
            self.receipt()
        self.proof["supplemental"].append(item)
        item["png"] = "../actions.png"
        with self.assertRaisesRegex(ValueError, "Configuration Activity metadata mismatch"):
            self.receipt()

    def _maximum_editor_fixture(self):
        folder = self.root / "pixel_6"
        folder.mkdir()
        (folder / "editor-interactions.txt").write_text(w.EDITOR_INTERACTIONS)
        (folder / "editor-maximum-dark.xml").write_text("<hierarchy/>")
        (folder / "configure-ids.tsv").write_text("\n".join(f"{kind}\t{i}" for i, kind in enumerate(w.KINDS, 1)) + "\n")
        for suffix in ("before", "after-cancel", "after-back", "after-save"):
            (folder / f"editor-instances-{suffix}.xml").write_text("<map/>")
        initial = specimen(folder / "configure/now.png", (90, 60))
        maximum = folder / "editor-maximum-dark.png"
        Image.new("RGB", (90, 60), "#253550").save(maximum)
        info = {"width": 90, "height": 60, "sha256": w.digest(initial)}
        return folder, maximum, info

    def test_maximum_editor_binds_released_checker_receipt_and_pixels(self):
        folder, maximum, info = self._maximum_editor_fixture()
        with patch.object(w, "_python") as check:
            row, receipt = w._maximum_editor_row(folder, SOURCE, self.root, info)
        self.assertEqual(check.call_count, 4)
        self.assertEqual(check.call_args_list[0].args[1], ["scripts/acceptance/configure_check.py", str(folder / "editor-maximum-dark.xml"), "now"])
        self.assertEqual(check.call_args_list[-1].args[1][-1], "3")
        self.assertEqual(row["id"], "now-config-maximum-dark")
        self.assertEqual(row["sha256"], w.digest(maximum))
        self.assertEqual(row["textScale"], "maximum")
        self.assertEqual(row["theme"], "dark")
        self.assertIn("200%", w._caption(row))
        self.assertEqual(receipt["fontScale"], 2.0)
        self.assertEqual(receipt["interactionReceiptSHA256"], w.digest(folder / "editor-interactions.txt"))
        self.assertEqual(receipt["xmlSHA256"], w.digest(folder / "editor-maximum-dark.xml"))

    def test_maximum_editor_rejects_bad_interactions_and_duplicate_or_wrong_extent(self):
        folder, maximum, info = self._maximum_editor_fixture()
        interactions = folder / "editor-interactions.txt"
        interactions.write_text("partial")
        with patch.object(w, "_python") as check:
            with self.assertRaisesRegex(ValueError, "successful native editor interactions"):
                w._maximum_editor_row(folder, SOURCE, self.root, info)
            check.assert_not_called()
        interactions.write_text(w.EDITOR_INTERACTIONS)
        with patch.object(w, "_python"):
            wrong_extent = info | {"height": 61}
            with self.assertRaisesRegex(ValueError, "PNG size"):
                w._maximum_editor_row(folder, SOURCE, self.root, wrong_extent)
            duplicate = info | {"sha256": w.digest(maximum)}
            with self.assertRaisesRegex(ValueError, "repeated its initial image"):
                w._maximum_editor_row(folder, SOURCE, self.root, duplicate)

    def test_unsafe_relative_symlink_and_duplicate_json_rejected(self):
        for relative in ("../escape.png", "/etc/passwd", "x//y.png", "x\\y.png", "./x.png"):
            with self.subTest(relative=relative), self.assertRaises(ValueError):
                w._safe_relative(self.folder, relative)
        link = self.folder / "symlink.png"
        link.symlink_to(self.image)
        with self.assertRaisesRegex(ValueError, "Unsafe widget evidence path"):
            w._safe_relative(self.folder, link.name)
        bad = self.folder / "bad.json"
        bad.write_text('{"sha":1,"sha":2}')
        with self.assertRaisesRegex(ValueError, "Duplicate JSON key"):
            w._read_json(bad)

    def test_original_manifest_not_rewritten_by_verifier_staging(self):
        original = (self.folder / "manifest.json").read_bytes()
        staged = self.root / "staged"
        w._copy_verifier_inputs(self.folder, staged)
        self.assertFalse((staged / "manifest.json").exists())
        self.assertEqual((staged / self.image.name).read_bytes(), self.image.read_bytes())
        (staged / "manifest.json").write_text("replacement")
        self.assertEqual((self.folder / "manifest.json").read_bytes(), original)

    def test_loader_refuses_missing_profile_before_running_verifier(self):
        with patch.object(w, "_verify_receipt") as verifier:
            with self.assertRaisesRegex(ValueError, "exactly four"):
                w.load_widgets(self.root, SOURCE)
            verifier.assert_not_called()


class WidgetPageTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.rows = []
        for device in w.DEVICES:
            is_apple = device in w.PLATFORMS["iOS"]
            for kind in w.KINDS:
                family = "small" if is_apple else "2x1"
                for theme in ("light", "dark"):
                    id = f"{kind}-{family}-{theme}"
                    path = id + ".png"
                    file = specimen(self.root / device / path)
                    self.rows.append(dict(profile=device, path=path, file=file, sha256=w.digest(file),
                        width=90, height=60, id=id, kind=kind, family=family, fixture="showcase",
                        settings={"color": "dark"}, renderMode="full", textScale="normal",
                        renderer="SwiftUI-ImageRenderer" if is_apple else "RemoteViews-applied",
                        theme=theme, minute=510, locked=False, supplemental=False, sourceRevision=SOURCE))
                if not is_apple:
                    path = f"configure/{kind}.png"
                    file = specimen(self.root / device / path, (100, 200))
                    self.rows.append(dict(profile=device, path=path, file=file, sha256=w.digest(file),
                        width=100, height=200, id=kind + "-config-activity", kind=kind, family="configure",
                        fixture="showcase-system-clock", settings=None, renderMode=None, textScale=None,
                        renderer="AVD-Production-Configure-Activity", theme=None, minute=None, locked=False,
                        supplemental=True, sourceRevision=SOURCE))
        self.addCleanup(self.temp.cleanup)

    def test_order_coverage_exact_bounds_and_geometry(self):
        pages, shapes, images, media, objects = w.build_current_widget_pages(self.rows, KEY, STAMP, tag="v9.9.9-beta.1", source=SOURCE)
        self.assertEqual([p["index"] for p in pages], [1, 2])
        self.assertEqual(len(images), len(self.rows))
        self.assertEqual(len(media), len(self.rows))
        self.assertEqual(len(objects), 2)  # Identical bytes deduplicated, cases kept.
        expected = {(r["profile"], r["path"], r["sha256"]) for r in self.rows}
        self.assertEqual({(r["profile"], r["path"], r["sha256"]) for r in images}, expected)
        for page in pages:
            pg = page["id"]
            nodes = shapes[pg]
            root_nodes = nodes[w.ROOT]["shapes"]
            self.assertEqual([nodes[s]["name"] for s in root_nodes[1:]],
                             [f"{i:02d} · {w.KIND_LABELS[k]}" for i,k in enumerate(w.KINDS, 1)])
            seen, stack = {w.ROOT}, [w.ROOT]
            while stack:
                parent = stack.pop()
                r = nodes[parent]
                for sid in r.get("shapes", []):
                    self.assertNotIn(sid, seen)
                    child = nodes[sid]
                    self.assertEqual(child["parentId"], parent)
                    self.assertEqual(child["frameId"], parent)
                    self.assertEqual(child["pageId"], pg)
                    if parent != w.ROOT:
                        self.assertGreaterEqual(child["x"], r["x"] - 1e-6)
                        self.assertGreaterEqual(child["y"], r["y"] - 1e-6)
                        self.assertLessEqual(child["x"]+child["width"], r["x"]+r["width"]+1e-6)
                        self.assertLessEqual(child["y"]+child["height"], r["y"]+r["height"]+1e-6)
                    seen.add(sid)
                    stack.append(sid)
            self.assertEqual(seen, set(nodes))
        for row in images:
            shape = shapes[row["pageId"]][row["imageId"]]
            self.assertTrue(math.isclose(shape["width"]/shape["height"], row["width"]/row["height"], rel_tol=1e-9))
            self.assertEqual(shape["fills"][0]["fillImage"]["id"], row["mediaId"])
            self.assertEqual(media[row["mediaId"]]["mediaId"], row["objectId"])
            self.assertNotIn("file", row)
        shuffled = self.rows.copy(); random.Random(12).shuffle(shuffled)
        self.assertEqual(w.build_current_widget_pages(shuffled, KEY, STAMP, tag="v9.9.9-beta.1", source=SOURCE), (pages, shapes, images, media, objects))

    def test_explicit_tag_and_exact_source_required(self):
        with self.assertRaises(TypeError):
            w.build_current_widget_pages(self.rows, KEY, STAMP)
        with self.assertRaisesRegex(ValueError, "Wrong widget page revision"):
            w.build_current_widget_pages(self.rows, KEY, STAMP, tag="v9.9.9-beta.1", source="e"*40)

    def test_incomplete_duplicate_and_tamper_fail(self):
        with self.assertRaisesRegex(ValueError, "Incomplete widget page inventory"):
            w.build_current_widget_pages([r for r in self.rows if r["profile"] != "iPad"], KEY, STAMP, tag="v9.9.9-beta.1", source=SOURCE)
        with self.assertRaisesRegex(ValueError, "Duplicate widget image path"):
            w.build_current_widget_pages([*self.rows, self.rows[0]], KEY, STAMP, tag="v9.9.9-beta.1", source=SOURCE)
        self.rows[0]["file"].write_bytes(b"not the previously verified PNG")
        with self.assertRaisesRegex(ValueError, "PNG changed"):
            w.build_current_widget_pages(self.rows, KEY, STAMP, tag="v9.9.9-beta.1", source=SOURCE)


if __name__ == "__main__":
    unittest.main()
