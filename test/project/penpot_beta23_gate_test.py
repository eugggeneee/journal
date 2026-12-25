"""Small independent negative tests for the publication gate; no network or writes to Git."""
import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("penpot_beta23_gate", ROOT / "scripts/project/penpot_beta23_gate.py")
gate = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(gate)


class GateTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.out = self.root / "atlas"
        self.out.mkdir()
        self.originals = self.root / "originals"
        self.originals.mkdir()
        (self.originals / "ios/portrait/light").mkdir(parents=True)
        (self.originals / "ios/portrait/light/test.png").write_bytes(b"fixture image")
        self.base = self.root / "old.penpot"
        self.current = self.out / (gate.NEW + ".penpot")
        self.plan = self.root / "plan.json"
        gate.dump(self.plan, {"publication": {"sourceRevision": "a" * 40},
                              "release": {"recipe": "b" * 40, "key": "c" * 64}})
        self.hash = hashlib.sha256(b"fixture image").hexdigest()

        self.write_archive(self.base, 57, "beta22")
        self.write_archive(self.current, 74, "beta23")
        self.refresh_manifest()
        self.addCleanup(patch.stopall)
        patch.object(gate, "BASE", self.base).start()
        patch.object(gate, "BASE_SIZE", self.base.stat().st_size).start()
        patch.object(gate, "BASE_SHA", gate.hash_file(self.base)).start()

    def write_archive(self, path, count, title, *, mutate=False, frame=True, duplicate=False, bad_index=False):
        with zipfile.ZipFile(path, "w") as archive:
            archive.writestr("manifest.json", json.dumps({"files": [{"id": "test", "name": title}]}))
            archive.writestr("files/test.json", json.dumps({"id": "test", "name": title}))
            for index in range(count):
                new_index = (index + 17 if index < 57 else index - 57) if count > 57 else index
                if bad_index and index < 2:
                    new_index = 18 - index
                archive.writestr(f"files/test/pages/{index}.json", json.dumps({"index": new_index,
                    "name": ("changed" if mutate and index == 0 else str(index))}))
            archive.writestr("objects/historical.png", b"fixture old")
            if count > 57 and frame:
                archive.writestr("objects/new.png", b"fixture image")
            if duplicate:
                archive.writestr("duplicate", b"1")
                archive.writestr("duplicate", b"2")

    def refresh_manifest(self):
        gate.dump(self.out / (gate.NEW + "-captures.json"), {
            "identity": {"tag": gate.TAG, "source": "a" * 40, "recipe": "b" * 40,
                         "releaseKey": "c" * 64},
            "images": [{"profile": "portrait", "path": "light/test.png", "sha256": self.hash}],
            "nativeImageCount": 1, "newPages": 17, "basePages": 57,
            "outputSHA256": gate.hash_file(self.current), "outputBytes": self.current.stat().st_size,
        })

    def verify(self):
        gate.verify(self.plan, self.out, self.originals)

    def test_exact_content(self):
        self.verify()
        result = json.loads((self.out / (gate.NEW + "-release.json")).read_text())
        self.assertEqual(result["pages"], 74)
        self.assertEqual(result["originalFrames"], 1)

    def test_historical_mutation(self):
        self.write_archive(self.current, 74, "beta23", mutate=True)
        with self.assertRaisesRegex(ValueError, "Historical page changed"):
            self.verify()

    def test_wrong_historical_page_index(self):
        self.write_archive(self.current, 74, "beta23", bad_index=True)
        with self.assertRaisesRegex(ValueError, "Historical page changed"):
            self.verify()

    def test_missing_original(self):
        self.write_archive(self.current, 74, "beta23", frame=False)
        with self.assertRaisesRegex(ValueError, "Missing original"):
            self.verify()

    def test_partial_pages(self):
        self.write_archive(self.current, 73, "beta23")
        with self.assertRaisesRegex(ValueError, "57 historical, one index and 16"):
            self.verify()

    def test_wrong_release_identity(self):
        manifest_path = self.out / (gate.NEW + "-captures.json")
        manifest = json.loads(manifest_path.read_text())
        manifest["identity"]["source"] = "d" * 40
        gate.dump(manifest_path, manifest)
        with self.assertRaisesRegex(ValueError, "identity mismatch"):
            self.verify()

    def test_manifest_missing_digest(self):
        gate.dump(self.out / (gate.NEW + "-captures.json"), {})
        with self.assertRaisesRegex(ValueError, "manifest missing"):
            self.verify()


if __name__ == "__main__":
    unittest.main()
