"""Synthetic, offline negative tests; fixture pixels are never native evidence."""
from copy import deepcopy
import hashlib
import importlib.util
import json
from pathlib import Path
import struct
import tempfile
import unittest
from unittest.mock import patch
import uuid
import zipfile
import zlib

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("penpot_beta25_gate", ROOT / "scripts/project/penpot_beta25_gate.py")
gate = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(gate)


def uid(key):
    return str(uuid.uuid5(uuid.NAMESPACE_URL, "journal-gate-test/" + key))


def png(rgb):
    def chunk(kind, raw):
        data = kind + raw
        return struct.pack(">I", len(raw)) + data + struct.pack(">I", zlib.crc32(data))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 2, 1, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(b"\x00" + bytes(rgb) * 2)) + chunk(b"IEND", b""))


def js(value):
    return json.dumps(value, ensure_ascii=False).encode()


def shape(sid, pg, parent, kind, x, y, w, h, shapes=None, fills=None):
    return {"id": sid, "pageId": pg, "parentId": parent, "frameId": parent, "type": kind,
            "x": x, "y": y, "width": w, "height": h, "shapes": shapes or [], "fills": fills or []}


class ArchiveTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.out = self.root / "out"; self.out.mkdir()
        self.base = self.root / "old.penpot"
        self.current = self.out / (gate.NEW + ".penpot")
        self.plan = self.root / "plan.json"
        self.captures = self.out / (gate.NEW + "-captures.json")
        self.file_id = uid("file")
        self.file = f"files/{self.file_id}.json"
        self.prefix = f"files/{self.file_id}/"
        self.metadata = {"id": self.file_id, "name": "Historical", "features": []}
        self.old = {"manifest.json": js({"type": "penpot/export-files", "version": 1, "files": [self.metadata]}),
                    self.file: js(self.metadata), "objects/history.png": png((1, 2, 3))}
        self.old_pages = []
        for i in range(gate.BASE_PAGES):
            name = self.prefix + f"pages/{uid('old-'+str(i))}.json"
            self.old_pages.append(name)
            self.old[name] = js({"id": uid("old-"+str(i)), "name": f"Old {i}", "index": i})
        self.write(self.base, self.old)
        self.addCleanup(patch.stopall)
        patch.object(gate, "BASE", self.base).start()
        patch.object(gate, "BASE_SIZE", self.base.stat().st_size).start()
        patch.object(gate, "BASE_SHA", gate.hash_file(self.base)).start()
        self.current_records = dict(self.old)
        self.title = {**self.metadata, "name": "Journal 1.1.1-beta.25"}
        self.current_records["manifest.json"] = js({"type": "penpot/export-files", "version": 1, "files": [self.title]})
        self.current_records[self.file] = js(self.title)
        for path in self.old_pages:
            row = json.loads(self.old[path]); row["index"] += gate.NEW_PAGES
            self.current_records[path] = js(row)
        self.app, self.widgets = {}, {}
        self.app_proofs = {"synthetic-app-receipt": True}
        self.widget_proofs = {"synthetic-widget-receipt": True}
        self.manifest = {"schema": "journal-penpot-app-widget-append-v2",
                         "identity": {"tag": gate.TAG, "source": gate.SOURCE, "recipe": "b"*40, "releaseKey": "c"*64},
                         "basePages": gate.BASE_PAGES, "baseSHA256": gate.BASE_SHA,
                         "newPages": gate.NEW_PAGES, "pages": [], "images": [],
                         "receipts": self.app_proofs, "widgetReceipts": self.widget_proofs}
        self.page(0, "index", [])
        self.page(1, "widget-ios", ["iPhone", "iPad"])
        self.page(2, "widget-android", ["pixel_6", "pixel_tablet"])
        profiles = ["portrait"] * 6 + ["android"] * 6 + ["iphone", "ipad", "pixel", "tablet"]
        for i, profile in enumerate(profiles, 3):
            self.page(i, profile, [profile])
        self.manifest["nativeImageCount"] = len(self.app)
        self.manifest["widgetImageCount"] = len(self.widgets)
        self.manifest["newMediaCount"] = len(self.app) + len(self.widgets)
        self.manifest["newObjectCount"] = self.manifest["newMediaCount"]
        self.refresh()
        gate.dump(self.plan, {"publication": {"sourceRevision": gate.SOURCE, "tag": gate.TAG},
                              "release": {"recipe": "b"*40, "key": "c"*64}})

    @staticmethod
    def write(path, records):
        with zipfile.ZipFile(path, "w") as archive:
            for name, value in records.items():
                archive.writestr(name, value)

    def refresh(self):
        self.write(self.current, self.current_records)
        self.manifest["outputSHA256"] = gate.hash_file(self.current)
        self.manifest["outputBytes"] = self.current.stat().st_size
        gate.dump(self.captures, self.manifest)

    def page(self, index, profile, entries):
        page_id = uid(f"page-{index}")
        path = self.prefix + f"pages/{page_id}"
        meta = {"id": page_id, "index": index, "name": f"beta.25 {profile} {index}"}
        self.current_records[path + ".json"] = js(meta)
        self.manifest["pages"].append({**meta, "profile": profile, "sceneCount": len(entries)})
        frame_ids = []
        for i, device in enumerate(entries):
            suffix = f"page-{index}-{device}"
            fid, sid, mid, oid = (uid(suffix + k) for k in ("-frame", "-image", "-media", "-object"))
            x, y, w, h = 2 + i * 22, 3, 10, 5
            frame_ids.append(fid)
            self.current_records[path + f"/{fid}.json"] = js(shape(fid,page_id,gate.ROOT,"frame",x-1,y-1,w+2,h+2,[sid]))
            fill = {"id": mid,"mtype":"image/png","keepAspectRatio":True,"width":2,"height":1}
            self.current_records[path + f"/{sid}.json"] = js(shape(sid,page_id,fid,"rect",x,y,w,h,fills=[{"fillImage":fill}]))
            data = png((index, i, 2)); sha = hashlib.sha256(data).hexdigest()
            self.current_records[self.prefix + f"media/{mid}.json"] = js({"id":mid,"mediaId":oid,"mtype":"image/png","width":2,"height":1})
            self.current_records[f"objects/{oid}.json"] = js({"id":oid,"contentType":"image/png","size":len(data)})
            self.current_records[f"objects/{oid}.png"] = data
            rel = f"fixture-{index}.png"
            inventory = self.widgets if index < 3 else self.app
            inventory[(device,rel)] = (sha,2,1)
            self.manifest["images"].append({"profile":device,"path":rel,"sha256":sha,"width":2,"height":1,
                "pageId":page_id,"frameId":fid,"imageId":sid,"mediaId":mid,"objectId":oid,"x":x,"y":y,"frameWidth":w,"frameHeight":h})
        self.current_records[path + f"/{gate.ROOT}.json"] = js(shape(gate.ROOT,page_id,gate.ROOT,"frame",0,0,.01,.01,frame_ids))

    def check_archive(self):
        self.refresh()
        return gate.verify_archive(self.current, self.manifest, self.app, self.widgets)

    def test_exact_archive(self):
        self.assertEqual(self.check_archive(), 76)

    def test_full_verify_summary(self):
        self.refresh()
        with patch.object(gate,"original_inventory",return_value=(self.app,self.app_proofs)), \
             patch.object(gate,"widget_inventory",return_value=(self.widgets,self.widget_proofs)):
            gate.verify(self.plan,self.out,self.root,self.root,self.root,self.root)
        data = json.loads((self.out / (gate.NEW + "-release.json")).read_text())
        self.assertEqual(data["pages"],76)
        self.assertEqual(data["originalFrames"],16)
        self.assertEqual(data["widgetFrames"],4)
        self.assertEqual(data["archiveSha256"],gate.hash_file(self.current))
        self.assertEqual(data["capturesSha256"],gate.hash_file(self.captures))

    def test_historical_page_index(self):
        path = self.old_pages[0]
        row = json.loads(self.current_records[path]); row["index"] += 1
        self.current_records[path]=js(row)
        with self.assertRaisesRegex(ValueError,"Historical page changed"):
            self.check_archive()

    def test_historical_png_changed(self):
        self.current_records["objects/history.png"] = png((1,2,4))
        with self.assertRaisesRegex(ValueError,"Historical entry changed"):
            self.check_archive()

    def test_unmanifested_object_rejected(self):
        self.current_records["objects/other.png"] = png((2,3,4))
        with self.assertRaisesRegex(ValueError,"Unexpected new ZIP record"):
            self.check_archive()

    def test_wrong_pixels_rejected_even_if_valid_png(self):
        row = self.manifest["images"][0]
        path = f'objects/{row["objectId"]}.png'
        self.current_records[path] = png((99,1,1))
        meta = path.removesuffix(".png")+".json"
        obj = json.loads(self.current_records[meta]); obj["size"] = len(self.current_records[path])
        self.current_records[meta] = js(obj)
        with self.assertRaisesRegex(ValueError,"Original PNG bytes changed"):
            self.check_archive()

    def test_widget_profile_misplaced(self):
        # Preserve evidence inventory while incorrectly mapping the iPhone's image to Android page.
        first = self.manifest["images"][0]; second = self.manifest["images"][2]
        first["pageId"] = second["pageId"]
        with self.assertRaisesRegex(ValueError,"Misplaced current widget"):
            self.check_archive()

    def test_shape_binding(self):
        row = self.manifest["images"][0]
        path = self.prefix + f'pages/{row["pageId"]}/{row["imageId"]}.json'
        image = json.loads(self.current_records[path]); image["fills"][0]["fillImage"]["id"] = uid("bad-media")
        self.current_records[path] = js(image)
        with self.assertRaisesRegex(ValueError,"media/object binding"):
            self.check_archive()

    def test_manifest_extent(self):
        self.manifest["images"][0]["frameWidth"] = 9
        with self.assertRaisesRegex(ValueError,"extent or aspect ratio"):
            self.check_archive()

    def test_duplicate_image(self):
        self.manifest["images"].append(dict(self.manifest["images"][0]))
        with self.assertRaisesRegex(ValueError,"duplicating"):
            self.check_archive()

    def test_missing_current_page(self):
        row = self.manifest["pages"].pop()
        with self.assertRaisesRegex(ValueError,"Manifest current page inventory"):
            self.check_archive()

    def test_wrong_profile_count(self):
        self.manifest["pages"][-1]["profile"] = "portrait"
        with self.assertRaisesRegex(ValueError,"Incomplete current app page groups"):
            self.check_archive()


class NativePlanTest(unittest.TestCase):
    def setUp(self):
        self.api = {}
        self.api[f"actions/runs/{gate.WIDGET_RUN}"] = {"id": gate.WIDGET_RUN, "run_attempt":gate.WIDGET_ATTEMPT,
            "name":"Release","path":".github/workflows/release.yml","head_sha":gate.SOURCE,"head_branch":"main",
            "status":"completed","conclusion":"success","html_url":"https://github.com/example/run"}
        def job(name, steps, job_id):
            return {"id":job_id,"name":name,"status":"completed","conclusion":"success",
                    "steps":[{"name":step,"conclusion":"success"} for step in steps]}
        jobs = [job("Подтвердить обязательные проверки",["Не считать пропуск успешной проверкой"],1),
                job("Публикация релиза",["Контрольные суммы","Создать релиз и приложить файлы"],2)]
        for i,(device,(aid,name,size,sha,job_name)) in enumerate(gate.WIDGET_ARTIFACTS.items(),3):
            steps = (["Render entire native family and state matrix","Verify every planned image and record exact source","Preserve full verified native matrix"]
                     if device in gate.APPLE else ["Verify every Android matrix image and record exact source","Preserve full verified Android matrix"])
            jobs.append(job(job_name,steps,i))
            self.api[f"actions/artifacts/{aid}"] = {"id":aid,"name":name,"size_in_bytes":size,"digest":"sha256:"+sha,
                "expired":False,"workflow_run":{"id":gate.WIDGET_RUN,"head_sha":gate.SOURCE,"head_branch":"main"}}
        self.api[f"actions/runs/{gate.WIDGET_RUN}/jobs?filter=latest&per_page=100"] = {"total_count":len(jobs),"jobs":jobs}
        self.jobs = jobs
        self.artifact = self.api[f"actions/artifacts/{gate.WIDGET_ARTIFACTS['iPhone'][0]}"]
        self.addCleanup(patch.stopall)
        patch.object(gate,"api",side_effect=lambda n:deepcopy(self.api[n])).start()

    def test_fully_pinned_receipts(self):
        run, artifacts = gate.widget_receipts(gate.SOURCE)
        self.assertEqual(run["headSha"],gate.SOURCE)
        self.assertEqual(set(artifacts),set(gate.WIDGET_ARTIFACTS))
        self.assertEqual(artifacts["iPhone"]["id"],18014037054)

    def test_cancelled_native_job_not_accepted(self):
        self.jobs[2]["conclusion"] = "cancelled"
        with self.assertRaisesRegex(ValueError,"Unsuccessful job"):
            gate.widget_receipts(gate.SOURCE)

    def test_partial_upload_not_accepted(self):
        self.artifact["name"] = "widget-v2-ios-partial-iPhone"
        with self.assertRaisesRegex(ValueError,"partial or altered"):
            gate.widget_receipts(gate.SOURCE)

    def test_wrong_digest_not_accepted(self):
        self.artifact["digest"] = "sha256:"+"f"*64
        with self.assertRaisesRegex(ValueError,"altered"):
            gate.widget_receipts(gate.SOURCE)

    def test_publish_requires_both_gate_and_release_job(self):
        self.jobs[0]["steps"][0]["conclusion"] = "skipped"
        with self.assertRaisesRegex(ValueError,"Required step not proven"):
            gate.widget_receipts(gate.SOURCE)

    def test_wrong_source_not_accepted(self):
        with self.assertRaisesRegex(ValueError,"Wrong native evidence"):
            gate.widget_receipts("a"*40)


class ReleaseReceiptTest(unittest.TestCase):
    def setUp(self):
        self.meta = {"sha":gate.SOURCE,"tag":gate.TAG,"channel":"beta","release_id":1234,
                     "assets":dict(gate.RELEASE_ASSETS)}
        self.release = {"id":1234,"tag_name":gate.TAG,"draft":False,"prerelease":True,
                        "published_at":"2026-12-28T01:58:22Z","html_url":"https://github.com/example/release",
                        "assets":[{"name":name,"digest":digest,"size":100,"state":"uploaded"}
                                  for name,digest in gate.RELEASE_ASSETS.items()]}

    def receipt(self):
        with patch.object(gate,"api",return_value=self.release):
            return gate.release_receipt(gate.SOURCE,self.meta)

    def test_exact_published_prerelease(self):
        result=self.receipt()
        self.assertEqual(len(result["assets"]),2)
        self.assertEqual(result["sourceRevision"],gate.SOURCE)

    def test_stale_extra_asset_rejected(self):
        self.release["assets"].append({"name":"stale.penpot","size":100,"digest":"sha256:"+"a"*64,"state":"uploaded"})
        with self.assertRaisesRegex(ValueError,"exactly the original APK and IPA"):
            self.receipt()

    def test_wrong_release_channel_rejected(self):
        self.release["prerelease"]=False
        with self.assertRaisesRegex(ValueError,"Not the exact published beta"):
            self.receipt()

if __name__ == "__main__":
    unittest.main()
