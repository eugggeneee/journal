"""Offline app atlas assembly checks; fixture PNGs are not native evidence."""

import hashlib
import json
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile
import zlib

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts" / "project"))
import penpot_current_builder as app


def png(w, h, value):
    def chunk(name, data):
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data) & 0xFFFFFFFF)
    return (
        bytes.fromhex("89504e470d0a1a0a")
        + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress((b"\x00" + bytes((value, 60, 190)) * w) * h))
        + chunk(b"IEND", b"")
    )


class TestCurrentAtlas(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.base = self.root / "base.penpot"
        self.output = self.root / "current.penpot"
        self.manifest = self.root / "current.json"
        import penpot_current as current
        self.identity = dict(tag="v1.1.1-beta.99",source="d"*40,recipe="b"*40,releaseKey="c"*64, releasePublishedAt="2026-12-30T01:02:03Z")
        self.base_sha=current.fresh_base(self.base,self.identity["releaseKey"])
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
    def run_append(self):
        return app.build_current(self.base, self.output, self.manifest, self.captures, self.receipts,
                          self.identity,
                          expected_sha=self.base_sha, expected_tag=self.identity["tag"], expected_source=self.identity["source"])

    def test_exact_current_pages(self):
        result = self.run_append()
        self.assertEqual(result["nativeImageCount"], 40)
        self.assertEqual(result["newMediaCount"], 40)
        self.assertEqual(result["newPages"], 17)
        self.assertEqual(result["outputSHA256"], app.digest(self.output))
        self.assertEqual(result, json.loads(self.manifest.read_text()))
        self.assertEqual([p["index"] for p in result["pages"]], list(range(17)))
        self.assertEqual([p["profile"] for p in result["pages"][:1]], ["index"])
        self.assertEqual(len(result["images"]), 40)
        self.assertLess(result["newObjectCount"], result["newMediaCount"])
        with zipfile.ZipFile(self.base) as before, zipfile.ZipFile(self.output) as after:
            self.assertEqual(len(before.namelist()),2)
            self.assertEqual(result["basePages"],0)
            self.assertNotIn("objects/archive.bin",after.namelist())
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

    def test_missing_app_theme_rejected(self):
        del self.captures["portrait"][2]["dark/home-default.png"]
        with self.assertRaisesRegex(ValueError, "Unpaired"):
            self.run_append()

    def test_wrong_release_identity_rejected_before_io(self):
        with patch.object(app, "git_head") as git:
            with self.assertRaisesRegex(ValueError, "Invalid beta.99 exact identity"):
                app.verified_inputs(self.root, self.root, self.root, "v1.1.1-beta.99", "a"*40, "b"*40, "c"*64, expected_tag=self.identity["tag"], expected_source=self.identity["source"])
            git.assert_not_called()

    def test_full_verifier_wired(self):
        with patch.object(app, "git_head") as git, patch.object(app.importlib, "import_module") as load:
            capture = load.return_value
            capture.__file__ = str(self.root / "scripts/screenshots/app_capture.py")
            capture.identity.return_value = {"tag": "v1.1.1-beta.99"}
            capture.complete.side_effect = ValueError("native receipt invalid")
            with self.assertRaisesRegex(ValueError, "native receipt invalid"):
                app.verified_inputs(self.root, self.root, self.root, "v1.1.1-beta.99", "d"*40, "b"*40, "c"*64, expected_tag=self.identity["tag"], expected_source=self.identity["source"])
            self.assertEqual(git.call_count, 2)
            capture.complete.assert_called_once_with(self.root, self.root, {"tag": "v1.1.1-beta.99"}, list(app.PROFILES))


if __name__ == "__main__":
    unittest.main()
