"""Offline publication-gate tests: immutable identity, originals and history."""
import importlib.util
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("penpot_beta24_gate", ROOT/"scripts/project/penpot_beta24_gate.py")
gate = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(gate)


class GateTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.out = self.root / "atlas"
        self.originals = self.root / "app"
        self.native = self.root / "native"
        for d in (self.out, self.originals, self.native):
            d.mkdir()
        self.base = self.root/"base.penpot"
        self.target = self.out/(gate.NEW+".penpot")
        self.plan = self.root/"plan.json"
        self.receipt = {"sourceRevision": gate.SOURCE, "tag": gate.TAG,
                        "runId": gate.NATIVE_RUN, "artifacts": [1,2,3,4]}
        self.native_expected = {}
        self.app_expected = {}
        for profile,prefix in gate.DIRS.items():
            directory = self.originals/prefix
            (directory/"light").mkdir(parents=True)
            image = directory/"light/test.png"
            image.write_bytes(profile.encode())
            gate.dump(directory/"capture.json", {"files":{"light/test.png":gate.hash_file(image)}, "sceneCount":1})
            gate.dump(directory/"proof.json", {})
            gate.dump(directory/"device.json", {})
            self.app_expected[("app",profile,"light/test.png")] = (gate.hash_file(image),*gate.SIZES[profile])
        for device in ("iphone","ipad","pixel","tablet"):
            d = self.native/device
            d.mkdir()
            image = d/"capture.png"
            image.write_bytes((device+" widget").encode())
            self.native_expected[("widget",device,image.relative_to(self.native).as_posix())] = (
                gate.hash_file(image), 180, 90)
        self.identity = {"tag": gate.TAG, "source": gate.SOURCE, "recipe": "b"*40, "releaseKey": "c"*64}
        gate.dump(self.plan, {"publication":{"sourceRevision":gate.SOURCE,"tag":gate.TAG},
                             "release":{"recipe": "b"*40,"key":"c"*64}, "nativeRun":gate.NATIVE_RUN})
        self.old = {"manifest.json": {"files":[{"id":"test","name":"old"}]},
                    "files/test.json":{"id":"test","name":"old"},
                    "objects/old.png":b"historical"}
        for n in range(gate.BASE_PAGES):
            self.old[f"files/test/pages/history-{n}.json"] = {"index":n,"id":f"history-{n}","name":f"history {n}"}
        self.write_archive(self.base, self.old)
        self.new = dict(self.old)
        for key, value in self.old.items():
            if "/pages/" in key:
                self.new[key] = {**value, "index": value["index"]+gate.NEW_PAGES}
        self.new.update({"manifest.json":{"files":[{"id":"test","name":"new"}]},
                         "files/test.json":{"id":"test","name":"new"}})
        self.pages = []
        self.rows = []
        n = 0
        root = "00000000-0000-0000-0000-000000000000"
        profiles = ["index", *gate.DIRS, *(list(gate.DIRS)*2)[:10], "native-ios","native-android"]
        for p in profiles:
            page = f"current-{n}"
            meta = {"index":n,"id":page,"name":f"new {n}"}
            base = f"files/test/pages/{page}"
            self.new[base+".json"] = meta
            entries = []
            if p not in profiles[:n]:
                entries = [(key,val) for key,val in {**self.app_expected,**self.native_expected}.items()
                           if (p == key[1] and key[0] == "app") or
                           (p == "native-ios" and key[0] == "widget" and key[1] in ("iphone","ipad")) or
                           (p == "native-android" and key[0] == "widget" and key[1] in ("pixel","tablet"))]
            self.pages.append({**meta,"profile":p,"sceneCount":len(entries)})
            root_record = {"id":root,"pageId":page,"shapes":[]}
            self.new[f"{base}/{root}.json"] = root_record
            for key, (sha,w,h) in entries:
                i = len(self.rows)
                sid,mid,oid = f"shape-{i}",f"media-{i}",f"object-{i}"
                evidence,profile,path = key
                original = self.originals/gate.DIRS[profile]/path if evidence == "app" else self.native/path
                self.rows.append({"evidence":evidence,"profile":profile,"path":path,"sha256":sha,
                                  "width":w,"height":h,"pageId":page,"imageId":sid,"mediaId":mid,
                                  "objectId":oid,"frameId":root})
                self.new[f"{base}/{sid}.json"] = {
                    "id":sid,"pageId":page,"parentId":root,"width":w,"height":h,
                    "fills":[{"fillImage":{"id":mid,"width":w,"height":h,"keepAspectRatio":True}}]}
                self.new[f"files/test/media/{mid}.json"] = {"id":mid,"mediaId":oid,"width":w,"height":h}
                self.new[f"objects/{oid}.json"] = {"id":oid,"size":original.stat().st_size}
                self.new[f"objects/{oid}.png"] = original.read_bytes()
                root_record["shapes"].append(sid)
            n += 1
        self.addCleanup(patch.stopall)
        patch.object(gate, "BASE", self.base).start()
        patch.object(gate, "BASE_SHA", gate.hash_file(self.base)).start()
        patch.object(gate, "BASE_SIZE", self.base.stat().st_size).start()
        patch.object(gate, "widget_inventory", return_value=(self.native_expected,self.receipt,{})).start()
        self.refresh()

    @staticmethod
    def write_archive(path, entries):
        with zipfile.ZipFile(path, "w") as archive:
            for n,x in entries.items():
                archive.writestr(n, x if isinstance(x,bytes) else json.dumps(x))

    def refresh(self):
        self.write_archive(self.target, self.new)
        _, receipts = gate.archive_inventory(self.originals)
        gate.dump(self.out/(gate.NEW+"-captures.json"), {
            "schema":"journal-penpot-app-widget-append-v1","identity": self.identity, "images":self.rows,
            "pages":self.pages,"receipts":receipts,"nativeReceipts":self.receipt,
            "appImageCount":len(self.app_expected),"widgetImageCount":len(self.native_expected),
            "nativeImageCount":len(self.rows),"newPages":gate.NEW_PAGES,"basePages":gate.BASE_PAGES,
            "baseSHA256":gate.BASE_SHA,"outputSHA256":gate.hash_file(self.target),"outputBytes":self.target.stat().st_size,
            "newObjectCount":len(self.rows),"newMediaCount":len(self.rows)})

    def verify(self):
        gate.verify(self.plan,self.out,self.originals,self.native)

    def test_exact_content(self):
        self.verify()
        summary = json.loads((self.out/(gate.NEW+"-release.json")).read_text())
        self.assertEqual((summary["pages"],summary["appFrames"],summary["widgetFrames"]), (76,6,4))

    def test_previous_page_changed(self):
        self.new["files/test/pages/history-0.json"] = {"index":5,"id":"history-0","name":"history 0"}
        self.refresh()
        with self.assertRaisesRegex(ValueError,"Historical page changed"):
            self.verify()

    def test_historical_media_mutation(self):
        self.new["objects/old.png"] = b"changed historical"
        self.refresh()
        with self.assertRaisesRegex(ValueError,"Historical entry changed"):
            self.verify()

    def test_wrong_historical_page_without_shift(self):
        p = self.new["files/test/pages/history-0.json"]
        p["index"] = 0
        self.refresh()
        with self.assertRaisesRegex(ValueError,"Historical page changed"):
            self.verify()

    def test_stage_refuses_existing_archive_before_any_write(self):
        self.verify()
        existing = self.base.parent/(gate.NEW+".penpot")
        existing.write_bytes(b"already published")
        with self.assertRaisesRegex(ValueError,"Never overwrite"):
            gate.stage(self.plan,self.out)
        self.assertEqual(existing.read_bytes(),b"already published")
        self.assertFalse((existing.parent/(gate.NEW+"-captures.json")).exists())

    def test_stage_refuses_changed_manifest_after_verification(self):
        self.verify()
        manifest = self.out/(gate.NEW+"-captures.json")
        manifest.write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError,"Output changed"):
            gate.stage(self.plan,self.out)
        self.assertFalse((self.base.parent/(gate.NEW+".penpot")).exists())

    def test_missing_original_widget_bytes(self):
        oid = self.rows[-1]["objectId"]
        self.new[f"objects/{oid}.png"] = b"bad"
        self.new[f"objects/{oid}.json"]["size"] = 3
        self.refresh()
        with self.assertRaisesRegex(ValueError,"Original screenshot byte mismatch"):
            self.verify()

    def test_swapped_screenshot_link(self):
        row = self.rows[0]
        self.new[f"files/test/media/{row['mediaId']}.json"]["mediaId"] = self.rows[1]["objectId"]
        self.refresh()
        with self.assertRaisesRegex(ValueError,"Broken image/media"):
            self.verify()

    def test_detached_image(self):
        row = self.rows[0]
        self.new[f"files/test/pages/{row['pageId']}/{row['frameId']}.json"]["shapes"] = []
        self.refresh()
        with self.assertRaisesRegex(ValueError,"Detached current page shape"):
            self.verify()

    def test_native_receipts_differ(self):
        with patch.object(gate,"widget_inventory",return_value=(self.native_expected,{**self.receipt,"runId":1},{})):
            with self.assertRaisesRegex(ValueError,"receipts mismatch"):
                self.verify()

    def test_widget_renderer_not_relabelled(self):
        key = next(iter(self.native_expected))
        with patch.object(gate,"widget_inventory",return_value=(self.native_expected,self.receipt,
                {key:{"renderer":"original platform renderer"}})):
            with self.assertRaisesRegex(ValueError,"provenance mismatch"):
                self.verify()

    def test_duplicate_manifest_row(self):
        self.rows.append(self.rows[0])
        self.refresh()
        with self.assertRaisesRegex(ValueError,"counts or archive digest"):
            self.verify()

    def test_release_identity_changes(self):
        self.identity["source"] = "9"*40
        self.refresh()
        with self.assertRaisesRegex(ValueError,"release identity mismatch"):
            self.verify()

    def test_extra_original_app_file(self):
        (self.originals/gate.DIRS["portrait"]/"unlisted.png").write_bytes(b"extra")
        with self.assertRaisesRegex(ValueError,"App files differ"):
            self.verify()


class PlanTest(unittest.TestCase):
    def setUp(self):
        self.gallery = "d"*40
        self.recipe = "b"*40
        self.key = "c"*64
        self.head = "e"*40
        self.meta = {"tag":gate.TAG,"sha":gate.SOURCE,"release_id":3,"assets":{}}
        self.rec = {"tag":gate.TAG,"source":gate.SOURCE,"channel":"beta","recipe":self.recipe,
                    "digest":"f"*64,"runner":"macos-26-intel","key":self.key}
        self.index = {"release":self.rec,"published":self.meta,"tree":"1"*40}
        self.active = {**self.index,"galleryTree":"2"*40,"path":f"app-screens/releases/{gate.TAG}/{self.key}"}
        self.current = self.active
        self.addCleanup(patch.stopall)
        patch.dict(os.environ, {"SOURCE_SHA":gate.SOURCE,"GALLERY_SHA":self.gallery,"GALLERY_KEY":self.key}).start()
        patch.object(gate,"latest",return_value=gate.TAG).start()
        patch.object(gate,"api",return_value={"object":{"sha":self.head}}).start()
        patch.object(gate,"identify",return_value=self.meta).start()
        patch.object(gate,"release_receipt",return_value={"tag":gate.TAG,"sourceRevision":gate.SOURCE}).start()
        patch.object(gate,"recipe_digest",return_value=self.rec["digest"]).start()
        patch.object(gate,"release_key",return_value=self.key).start()
        def fake_git(*args):
            if args[0] == "merge-base":
                return ""
            if args[0] == "show":
                return "landscape-v1"
            if args[0] == "rev-parse":
                if args[1] == "refs/remotes/origin/screenshots":
                    return self.head
                return "2"*40 if args[1].endswith("pack/beta") else "1"*40
            raise AssertionError(args)
        patch.object(gate,"git",side_effect=fake_git).start()
        patch.object(gate,"raw",side_effect=lambda ref,path: self.current if ref==self.head and "/channels/" in path
                     else self.active if "/channels/" in path else self.index).start()

    def test_exact_plan(self):
        self.assertEqual(gate.plan()["galleryCommit"],self.gallery)

    def test_wrong_source(self):
        with patch.dict(os.environ,{"SOURCE_SHA":"0"*40}), self.assertRaisesRegex(ValueError,"Invalid exact"):
            gate.plan()

    def test_superseded_beta(self):
        with patch.object(gate,"latest",return_value="v1.1.1-beta.25"), self.assertRaisesRegex(ValueError,"no longer"):
            gate.plan()

    def test_active_gallery_changed(self):
        self.current = {**self.active,"path":"different path"}
        with self.assertRaisesRegex(ValueError,"no longer the active"):
            gate.plan()

    def test_invalid_recipe(self):
        with patch.object(gate,"recipe_digest",return_value="0"*64), self.assertRaisesRegex(ValueError,"recipe digest"):
            gate.plan()


if __name__ == "__main__":
    unittest.main()
