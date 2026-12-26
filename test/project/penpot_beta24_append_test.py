"""Offline assembly tests. Synthetic app/widget receipts are never release evidence."""
import json
from pathlib import Path
import unittest
from unittest.mock import patch
import zipfile

import penpot_beta23_append_test as fixtures
import append_beta23 as app
import append_beta24 as beta24


class TestBeta24(unittest.TestCase):
    def setUp(self):
        self.fixture=fixtures.TestAppend()
        self.fixture.setUp()
        self.addCleanup(self.fixture.tearDown)
        f=self.fixture
        f.identity["tag"]=beta24.TAG
        self.native=f.root/"native"
        self.native.mkdir()
        self.rows=[]
        self.receipts={}
        for profile in ("iphone","ipad","pixel","tablet"):
            ios=profile in ("iphone","ipad")
            device_dir=self.native/profile
            device_dir.mkdir()
            for i,kind in enumerate(app.WIDGET_KINDS if not ios else app.WIDGET_KINDS[:-1]):
                family="medium" if ios else "configure" if kind=="configuration" else "4x2"
                for variant in ("light","dark"):
                    cid=f"{kind}-{family}-{variant}"
                    path=device_dir/(cid+".png")
                    dimensions=(120,63+i)
                    # Artwork deliberately identical across devices; keep distinct evidence records.
                    path.write_bytes(fixtures.png(*dimensions,31+i))
                    self.rows.append(dict(profile=profile,kind=kind,family=family,
                                          captureId=cid,width=dimensions[0],height=dimensions[1],
                                          renderer="synthetic",fixture="Synthetic",
                                          textScale="normal",renderMode="full",path=path,sha256=app.digest(path),
                                          **({"widgetKind":"now"} if kind=="configuration" else {})))
            self.receipts[profile]={"synthetic":True}

    def append(self):
        f=self.fixture
        return app.append(f.base,f.output,f.manifest,f.captures,f.receipts,f.identity,
                          expected_sha=f.base_sha,widget_rows=self.rows,
                          native_receipts=self.receipts,native_root=self.native,current_first=True)

    def test_widget_and_app_complete_exact_preservation(self):
        result=self.append(); f=self.fixture
        self.assertEqual(result["appImageCount"],40)
        self.assertEqual(result["widgetImageCount"],60)
        self.assertEqual(result["nativeImageCount"],100)
        self.assertEqual(result["newPages"],19)
        self.assertEqual(result["newMediaCount"],100)
        self.assertEqual(result["outputSHA256"],app.digest(f.output))
        self.assertEqual(result,json.loads(f.manifest.read_text()))
        self.assertEqual(result["nativeReceipts"],self.receipts)
        self.assertEqual([p["index"] for p in result["pages"]],list(range(19)))
        widget_pages=result["pages"][-2:]
        self.assertEqual([p["profile"] for p in widget_pages],["native-ios","native-android"])
        self.assertEqual([p["sceneCount"] for p in widget_pages],[28,32])
        with zipfile.ZipFile(f.base) as before, zipfile.ZipFile(f.output) as after:
            for n in before.namelist():
                if n.startswith(f.prefix+"pages/") and n.count("/")==3 and n.endswith(".json"):
                    old_page=json.loads(before.read(n)); current_page=json.loads(after.read(n))
                    self.assertEqual(old_page["index"],0)
                    self.assertEqual(current_page["index"],19)
                    self.assertEqual({**old_page,"index":19},current_page)
                elif n not in ("manifest.json",f.filemeta):
                    self.assertEqual(after.read(n),before.read(n))
            rows=[r for r in result["images"] if r["evidence"]=="widget"]
            self.assertEqual(len({(r["profile"],r["scene"]) for r in rows}),len(rows))
            for r in rows:
                self.assertEqual(after.read(f'objects/{r["objectId"]}.png'), (self.native/r["path"]).read_bytes())
                self.assertAlmostEqual(r["frameWidth"]/r["frameHeight"],r["width"]/r["height"])
            self.assertLess(len({r["objectId"] for r in rows}),len(rows))
            # The kind lanes in both platform pages have identical horizontal order.
            for page in widget_pages:
                first_x={}
                for row in rows:
                    if row["pageId"]==page["id"]:
                        first_x.setdefault(row["kind"],row["x"])
                self.assertEqual(list(first_x),[k for k in app.WIDGET_KINDS if k in first_x])
                self.assertEqual(list(first_x.values()),sorted(first_x.values()))
            self.assertIsNone(after.testzip())

    def test_current_first_shifts_all_historical_pages_not_shapes(self):
        f=self.fixture
        with zipfile.ZipFile(f.base,"a") as z:
            # Physical ZIP order intentionally differs from historical canvas order.
            for index in (3,1,2):
                pg=app.uid(f.identity["releaseKey"],"archived",str(index))
                path=f.prefix+"pages/"+pg
                z.writestr(path+".json",app.encode(dict(id=pg,name=f"Архив {index}",index=index)))
                z.writestr(path+"/"+app.ROOT+".json",app.encode(dict(id=app.ROOT,shapes=[])))
        f.base_sha=app.digest(f.base)
        result=self.append()
        self.assertEqual(result["basePages"],4)
        self.assertEqual(result["newPages"],19)
        with zipfile.ZipFile(f.base) as before, zipfile.ZipFile(f.output) as after:
            all_pages=[json.loads(after.read(n)) for n in after.namelist()
                       if n.startswith(f.prefix+"pages/") and n.count("/")==3 and n.endswith(".json")]
            ordered=sorted(all_pages,key=lambda row:row["index"])
            self.assertEqual([row["index"] for row in ordered],list(range(23)))
            self.assertEqual([row["id"] for row in ordered[:19]],[row["id"] for row in result["pages"]])
            for n in before.namelist():
                if n.startswith(f.prefix+"pages/") and n.count("/")==3 and n.endswith(".json"):
                    historical=json.loads(before.read(n))
                    self.assertEqual({**historical,"index":historical["index"]+19},json.loads(after.read(n)))
                elif n not in ("manifest.json",f.filemeta):
                    self.assertEqual(before.read(n),after.read(n))

    def test_missing_kind_refuses_partial_atlas(self):
        self.rows=[r for r in self.rows if not (r["profile"]=="tablet" and r["kind"]=="configuration")]
        with self.assertRaisesRegex(ValueError,"Missing widget kinds"):
            self.append()
        self.assertFalse(self.fixture.output.exists())
        self.assertFalse(self.fixture.manifest.exists())

    def test_wrong_png_dimensions_rejected(self):
        self.rows[-1]["width"]+=1
        with self.assertRaisesRegex(ValueError,"Native widget image changed"):
            self.append()

    def test_image_changed_rejected(self):
        self.rows[-1]["path"].write_bytes(b"corrupt")
        with self.assertRaisesRegex(ValueError,"Native widget image changed"):
            self.append()
        self.assertFalse(self.fixture.output.exists())

    def test_duplicate_widget_capture_rejected(self):
        self.rows.append(self.rows[0])
        with self.assertRaisesRegex(ValueError,"Duplicate original widget identity"):
            self.append()

    def test_external_path_rejected(self):
        path=self.fixture.root/"outside.png"; path.write_bytes(self.rows[0]["path"].read_bytes())
        self.rows[0]["path"]=path
        with self.assertRaisesRegex(ValueError,"outside verified native root"):
            self.append()

    def test_new_verifier_still_requires_exact_tag_and_all_profiles(self):
        f=self.fixture
        with patch.object(app,"git_head"), patch.object(app.importlib,"import_module") as load:
            capture=load.return_value
            capture.identity.return_value={"tag":beta24.TAG}
            capture.complete.side_effect=ValueError("native gallery incomplete")
            with self.assertRaisesRegex(ValueError,"native gallery incomplete"):
                app.verified_inputs(f.root,f.root,f.root,beta24.TAG,"a"*40,"b"*40,"c"*64,expected_tag=beta24.TAG)
            capture.complete.assert_called_once_with(f.root,f.root,{"tag":beta24.TAG},list(app.PROFILES))
            with self.assertRaisesRegex(ValueError,"Invalid v1.1.1-beta.24"):
                app.verified_inputs(f.root,f.root,f.root,app.TAG,"a"*40,"b"*40,"c"*64,expected_tag=beta24.TAG)


if __name__=="__main__":
    unittest.main()
