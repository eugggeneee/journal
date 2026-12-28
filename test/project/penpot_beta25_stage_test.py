"""Offline receipt-bound staging tests. No network, Git writes, or real atlas mutation."""
from pathlib import Path
import hashlib
import json
import os
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/project"))
import penpot_beta25_stage as stage


class StageTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name) / "repo"
        self.out = Path(tmp.name) / "atlas"
        self.out.mkdir()
        self.folder = self.root / stage.FOLDER
        self.folder.mkdir(parents=True)
        self.source = "4" * 40
        self.recipe = "5" * 40
        self.key = "6" * 64
        self.plan = Path(tmp.name) / "plan.json"
        self.data = {
            "publication": {"schema": "journal-published-release-v1", "tag": stage.TAG, "sourceRevision": self.source,
                            "releaseURL": f"{stage.REPO}/releases/tag/{stage.TAG}", "releaseId": 123,
                            "publishedAt": "2026-12-28T01:58:00Z",
                            "assets": [{"name": f"Journal-{stage.TAG}-android.apk", "digest": "sha256:" + "a" * 64, "size": 13},
                                       {"name": f"Journal-{stage.TAG}-ios.ipa", "digest": "sha256:" + "b" * 64, "size": 15}]},
            "release": {"tag": stage.TAG, "source": self.source, "recipe": self.recipe,
                        "channel": "beta", "key": self.key},
            "path": f"app-screens/releases/{stage.TAG}/{self.key}",
            "galleryCommit": "7" * 40,
            "widgetRun": {"id": 52191178118, "runAttempt": 5, "headSha": self.source},
            "widgetArtifacts": {dev: {"id": aid, "run": stage.WIDGET_RUN, "digest": "sha256:" + "f" * 64,
                                      "size": 10, "jobId": 1,
                                      "name": f"{'widget-v2-ios-render' if dev in {'iPhone', 'iPad'} else 'widget-v2-android'}-{dev}-{stage.WIDGET_RUN}"}
                                for dev, aid in stage.WIDGET_IDS.items()},
        }
        self.write_json(self.plan, self.data)
        self.artifact = self.out / (stage.NEW + ".penpot")
        self.artifact.write_bytes(b"checked Penpot bytes")
        self.capturefile = self.out / (stage.NEW + "-captures.json")
        self.receiptfile = self.out / (stage.NEW + "-release.json")
        self.capture = {
            "identity": {"tag": stage.TAG, "source": self.source, "recipe": self.recipe,
                         "releaseKey": self.key},
            "basePages": 57, "newPages": 19, "nativeImageCount": 3, "widgetImageCount": 4,
            "images": [{}] * 7,
            "outputSHA256": self.hash_file(self.artifact), "outputBytes": self.artifact.stat().st_size,
        }
        self.write_json(self.capturefile, self.capture)
        self.receipt = {
            "archiveSha256": self.hash_file(self.artifact), "archiveBytes": self.artifact.stat().st_size,
            "capturesSha256": self.hash_file(self.capturefile), "originalFrames": 3, "widgetFrames": 4,
            "pages": 76, "gallery": self.data, "release": self.data["publication"],
        }
        self.write_json(self.receiptfile, self.receipt)
        self.docs = {
            self.folder / "README.md": "# Penpot\n\n## Текущий экспорт · 1.1.1-beta.22\n\nИстория 22.\n",
            self.root / "docs/designs/README.md": (
                "# Макеты Journal\n\nАктуальный атлас: [Journal 1.1.1-beta.22](penpot/Journal-1.1.1-beta.22.penpot) · "
                "[кадры и источники](penpot/Journal-1.1.1-beta.22-captures.json).\n\n"
                "[Предыдущий атлас Journal 1.1.1-beta.20](historic).\n"),
            self.folder / "STATES.md": "# Состояния Journal · 1.1.1-beta.22\n\n## 01–14 · 1.1.1-beta.22\n\nИстория 22.\n",
            self.root / "docs/handbook/design/penpot.md": (
                "# Атлас\n\nВ **1.1.1-beta.22** страницы сохранены.\n\n"
                "### Обновление атласа после beta.23\n\nИстория 23.\n"),
            self.root / "docs/handbook/engineering/delivery.md": "# Доставка\n\nИстория выпусков.\n",
        }
        for path, content in self.docs.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content, encoding="utf-8")
        self.base = self.folder / "Journal-1.1.1-beta.22.penpot"
        self.base.write_bytes(b"base untouched")

    @staticmethod
    def write_json(path, value):
        path.write_text(json.dumps(value, sort_keys=True), encoding="utf-8")

    @staticmethod
    def hash_file(path):
        return hashlib.sha256(path.read_bytes()).hexdigest()

    def run_stage(self):
        stage.stage(self.plan, self.out, root=self.root)

    def assert_no_stage(self):
        for src in (self.artifact, self.capturefile, self.receiptfile):
            self.assertFalse((self.folder / src.name).exists())
        for path, content in self.docs.items():
            self.assertEqual(path.read_text(encoding="utf-8"), content)
        self.assertEqual(self.base.read_bytes(), b"base untouched")

    def test_stage_exact_receipt_and_historical_catalog(self):
        self.run_stage()
        for src in (self.artifact, self.capturefile, self.receiptfile):
            self.assertEqual((self.folder / src.name).read_bytes(), src.read_bytes())
        self.assertEqual(self.base.read_bytes(), b"base untouched")
        catalog = (self.folder / "README.md").read_text()
        self.assertIn("## Текущий экспорт · 1.1.1-beta.25", catalog)
        self.assertIn("## Исторический экспорт · 1.1.1-beta.22\n\nИстория 22.", catalog)
        self.assertIn("Всего новых кадров: 7. Оригиналы экранов приложения из iOS Simulator и Android Emulator: 3.", catalog)
        self.assertIn("Кадры контрольной матрицы системных виджетов: 4", catalog)
        self.assertIn("20–76", catalog)
        self.assertIn("Живой импорт и клики в Penpot не проверялись", catalog)
        self.assertIn("не фотографии физических устройств", catalog)
        self.assertIn(self.receipt["archiveSha256"], catalog)
        self.assertIn(self.source, catalog)
        designs = (self.root / "docs/designs/README.md").read_text()
        self.assertIn(f"[проверка](penpot/{stage.NEW}-release.json)", designs)
        self.assertIn("[Предыдущий атлас Journal 1.1.1-beta.22]", designs)
        self.assertIn("[Архив Journal 1.1.1-beta.20](historic)", designs)
        self.assertIn("## 01–14 · 1.1.1-beta.22\n\nИстория 22.", (self.folder / "STATES.md").read_text())
        self.assertIn("История 23.", (self.root / "docs/handbook/design/penpot.md").read_text())
        self.assertIn("История выпусков.\n\n### Проверенный выпуск v1.1.1-beta.25",
                      (self.root / "docs/handbook/engineering/delivery.md").read_text())
        with self.assertRaisesRegex(ValueError, "Never overwrite an existing version"):
            self.run_stage()

    def test_archive_tamper(self):
        self.artifact.write_bytes(b"wrong")
        with self.assertRaisesRegex(ValueError, "Output changed after verification"):
            self.run_stage()
        self.assert_no_stage()

    def test_capture_tamper(self):
        self.capture["images"][0]["unexpected_change"] = True
        self.write_json(self.capturefile, self.capture)
        with self.assertRaisesRegex(ValueError, "Capture manifest changed after verification"):
            self.run_stage()
        self.assert_no_stage()

    def test_wrong_plan(self):
        self.data["galleryCommit"] = "8" * 40
        self.write_json(self.plan, self.data)
        with self.assertRaisesRegex(ValueError, "Verification receipt mismatch"):
            self.run_stage()
        self.assert_no_stage()

    def test_incomplete_count(self):
        self.capture["widgetImageCount"] = 3
        self.write_json(self.capturefile, self.capture)
        self.receipt["capturesSha256"] = self.hash_file(self.capturefile)
        self.write_json(self.receiptfile, self.receipt)
        with self.assertRaisesRegex(ValueError, "counts mismatch"):
            self.run_stage()
        self.assert_no_stage()

    def test_incomplete_widget_devices(self):
        del self.data["widgetArtifacts"]["iPad"]
        self.write_json(self.plan, self.data)
        self.receipt["gallery"] = self.data
        self.write_json(self.receiptfile, self.receipt)
        with self.assertRaisesRegex(ValueError, "four native widget device proofs"):
            self.run_stage()
        self.assert_no_stage()

    def test_wrong_widget_artifact_id(self):
        self.data["widgetArtifacts"]["iPad"]["id"] = 1
        self.write_json(self.plan, self.data)
        self.receipt["gallery"] = self.data
        self.write_json(self.receiptfile, self.receipt)
        with self.assertRaisesRegex(ValueError, "Wrong native widget artifact proof"):
            self.run_stage()
        self.assert_no_stage()

    def test_wrong_release_assets(self):
        self.data["publication"]["assets"].pop()
        self.write_json(self.plan, self.data)
        self.receipt["gallery"] = self.data
        self.receipt["release"] = self.data["publication"]
        self.write_json(self.receiptfile, self.receipt)
        with self.assertRaisesRegex(ValueError, "two verified published installers"):
            self.run_stage()
        self.assert_no_stage()

    def test_preflight_duplicate_catalog_anchor(self):
        path = self.root / "docs/handbook/design/penpot.md"
        self.docs[path] += "\nВ **1.1.1-beta.22**\n"
        path.write_text(self.docs[path])
        with self.assertRaisesRegex(ValueError, "exactly one catalog anchor"):
            self.run_stage()
        self.assert_no_stage()

    def test_existing_destination_rejects_all_new_files(self):
        existing = self.folder / self.receiptfile.name
        existing.write_bytes(b"already here")
        with self.assertRaisesRegex(ValueError, "Never overwrite an existing version"):
            self.run_stage()
        self.assertEqual(existing.read_bytes(), b"already here")
        existing.unlink()
        self.assert_no_stage()

    def test_broken_symlink_destination_rejected(self):
        existing = self.folder / self.receiptfile.name
        existing.symlink_to(self.folder / "missing")
        with self.assertRaisesRegex(ValueError, "Never overwrite an existing version"):
            self.run_stage()
        self.assertTrue(existing.is_symlink())
        existing.unlink()
        self.assert_no_stage()

    def test_failed_catalog_switch_rolls_back(self):
        actual_replace = os.replace
        counter = 0

        def fail_second(src, dest):
            nonlocal counter
            counter += 1
            if counter == 2:
                raise OSError("synthetic failure")
            return actual_replace(src, dest)

        with patch.object(stage.os, "replace", side_effect=fail_second), self.assertRaisesRegex(OSError, "synthetic failure"):
            self.run_stage()
        self.assert_no_stage()


if __name__ == "__main__":
    unittest.main()
