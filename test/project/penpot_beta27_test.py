"""Release-bound native atlas tests. Synthetic fixtures are never published."""
import contextlib
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import uuid
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts/project"))
import penpot_beta27 as new
import penpot_beta25_integration_test as old


class Beta27RoundTrip(old.PenpotBeta25IntegrationTest):
    def setUp(self):
        super().setUp()
        # The previous atlas has 76 pages; preserve every historical record.
        with zipfile.ZipFile(self.base, "a") as archive:
            for index in range(57, 76):
                name = self.prefix + "pages/" + str(uuid.uuid4()) + ".json"
                self.old_pages.append(name)
                pg = name.removesuffix(".json").split("/")[-1]
                archive.writestr(name, old.encode(dict(id=pg, name=f"Archive {index}", index=index)))
                archive.writestr(name.removesuffix(".json") + "/" + old.builder.ROOT + ".json",
                                 old.encode(dict(id=old.builder.ROOT, shapes=[])))
        self.base_sha = old.builder.digest(self.base)
        self.identity["tag"] = new.TAG
        self.identity["source"] = "d" * 40
        self.target = self.out / (new.NEW + ".penpot")
        self.capture_json = self.out / (new.NEW + "-captures.json")
        for r in self.widget_rows:
            r["sourceRevision"] = self.identity["source"]
        for r in self.widget_proofs.values():
            r["sha"] = self.identity["source"]
        data = {"publication": {"tag": new.TAG, "sourceRevision": self.identity["source"]},
                "release": {"recipe": self.identity["recipe"], "key": self.identity["releaseKey"]},
                "widgetRun": {"id": 19, "runAttempt": 1},
                "widgetArtifacts": {d: dict(id=i+1, name=d, size=1, digest="sha256:"+"b"*64)
                                    for i,d in enumerate(new.DEVICES)}}
        old.gate.dump(self.plan, data)
        for k,v in (("BASE",self.base), ("BASE_SHA",self.base_sha), ("BASE_BYTES",self.base.stat().st_size)):
            self.stack.enter_context(patch.object(new,k,v))
        self.stack.enter_context(new.archive_policy(data))

    def build(self):
        return old.builder.append(self.base, self.target, self.capture_json, self.captures,
                                  self.app_proofs, self.identity, widget_rows=self.widget_rows,
                                  widget_receipts=self.widget_proofs, expected_sha=self.base_sha,
                                  expected_tag=new.TAG, expected_source=self.identity["source"],
                                  expected_base_pages=76)

    def test_roundtrip_real_layout_and_gate(self):
        result = self.build()
        self.verify()
        summary = json.loads((self.out / (new.NEW+"-release.json")).read_text())
        self.assertEqual(summary["pages"], 95)
        self.assertEqual(summary["originalFrames"], len(self.app_rows))
        self.assertEqual(summary["widgetFrames"], len(self.expected_widgets))
        self.assertEqual([pg["profile"] for pg in result["pages"][:3]], ["index","widget-ios","widget-android"])
        self.assertTrue(all("beta.27" in pg["name"] for pg in result["pages"]))
        with zipfile.ZipFile(self.base) as before, zipfile.ZipFile(self.target) as after:
            for name in before.namelist():
                if name in self.old_pages:
                    b = json.loads(before.read(name)); b["index"] += 19
                    self.assertEqual(b,json.loads(after.read(name)))
                elif name not in ("manifest.json",self.meta):
                    self.assertEqual(before.read(name),after.read(name))
        self.assertEqual(old.builder.digest(self.base),self.base_sha)
        self.verified_app.assert_called_once()
        self.verified_widgets.assert_called_once()


class NativeReceiptTest(unittest.TestCase):
    def setUp(self):
        self.src = "f"*40
        self.run = dict(id=19, head_sha=self.src, path=".github/workflows/widget-probes.yml",
                        head_branch="main", event="workflow_dispatch", status="completed",
                        conclusion="success",run_attempt=2,html_url="https://github.com/example",
                        repository={"id":1,"full_name":new.REPO},
                        head_repository={"id":1,"full_name":new.REPO})
        self.jobs = []
        self.files = []
        for i,d in enumerate(new.DEVICES,1):
            apple=d in ("iPhone","iPad")
            steps= ["Render entire native family and state matrix","Verify every planned image and record exact source",
                    "Preserve full verified native matrix"] if apple else [
                    "Verify every Android matrix image and record exact source","Preserve full verified Android matrix"]
            self.jobs.append(dict(name=f"{'apple' if apple else 'android'} ({d})",id=i,status="completed",
                                  conclusion="success",steps=[dict(name=s,conclusion="success") for s in steps]))
            name=f"widget-v2-ios-render-{d}-19" if apple else f"widget-v2-android-{d}-19"
            self.files.append(dict(id=100+i,name=name,size_in_bytes=100,digest="sha256:"+"a"*64,expired=False,created_at="2026-12-28T07:00:00Z",
                                   workflow_run=dict(id=19,head_sha=self.src,head_branch="main",
                                                     repository_id=1,head_repository_id=1)))

    def api(self, route):
        if route=="actions/runs/19":
            return self.run
        if route=="actions/runs/19/jobs?filter=latest&per_page=100":
            return dict(total_count=len(self.jobs),jobs=self.jobs)
        if route=="actions/runs/19/artifacts?per_page=100":
            return dict(total_count=len(self.files),artifacts=self.files)
        return next(f for f in self.files if f["id"]==int(route.rsplit("/",1)[-1]))

    def native(self):
        with patch.object(new,"api",self.api):
            return new.native_receipts(19,self.src)

    def test_exact_native(self):
        run, receipts=self.native()
        self.assertEqual(run["headSha"],self.src)
        self.assertEqual(set(receipts),set(new.DEVICES))

    def test_wrong_source_and_fork(self):
        self.run["head_sha"]="a"*40
        with self.assertRaises(ValueError): self.native()
        self.run["head_sha"]=self.src
        self.run["head_repository"]={"id":2,"full_name":new.REPO}
        with self.assertRaises(ValueError): self.native()

    def test_incomplete_or_skipped_required_step(self):
        self.jobs[0]["steps"][-1]["conclusion"]="skipped"
        with self.assertRaises(ValueError): self.native()
        self.jobs[0]["steps"][-1]["conclusion"]="success"
        self.files.pop()
        with self.assertRaises(ValueError): self.native()

    def test_expired_or_mismatched_artifact(self):
        self.files[0]["expired"]=True
        with self.assertRaises(ValueError): self.native()
        self.files[0]["expired"]=False
        self.files[0]["workflow_run"]["head_sha"]="d"*40
        with self.assertRaises(ValueError): self.native()

    def test_latest_attempt_never_falls_back(self):
        older = dict(self.files[0], id=999, created_at="2026-12-28T05:00:00Z")
        self.files.append(older)
        self.assertEqual(self.native()[1]["iPhone"]["id"],101)
        self.files[0]["expired"] = True
        with self.assertRaises(ValueError): self.native()

    def test_release_native_jobs(self):
        self.run["path"]=".github/workflows/release.yml"
        for j in self.jobs:
            j["name"]="native / "+j["name"]
        self.assertEqual(len(self.native()[1]),4)

    def test_new_app_gallery_group_mapping(self):
        from append_beta23 import group_for
        contexts = {
            "home-artwork-": "Главная", "home-artwork-folded-": "Главная",
            "schedule-artwork-": "Расписание", "grades-artwork-": "Отметки и пропуски",
            "subject-artwork-": "Отметки и пропуски", "absences-artwork-": "Отметки и пропуски",
            "settings-artwork-": "Настройки", "appearance-artwork-": "Настройки",
            "absence-settings-artwork-": "Настройки", "settings-extensions-artwork-": "Настройки",
            "tasks-artwork-empty-": "Задания и пометки", "subject-artwork-empty-": "Отметки и пропуски",
        }
        for prefix, section in contexts.items():
            for n in range(1,11):
                self.assertEqual(group_for(f"{prefix}{n:02d}"),section)
        for id in ("settings-extensions","settings-extensions-catalog","settings-extensions-privacy",
                   "settings-extensions-help","settings-extensions-help-details"):
            self.assertEqual(group_for(id),"Настройки")
        for kind in ("now","schedule","tasks","grades","absences","week","actions"):
            for suffix in ("","-details"):
                self.assertEqual(group_for(f"settings-extension-{kind}{suffix}"),"Настройки")
        with self.assertRaises(ValueError): group_for("settings-extension-unknown")

    def test_real_editor_rows_require_verified_selection_and_png(self):
        from penpot_beta25_widgets import _motif_editor_rows
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "pixel_6"
            root.mkdir()
            captures = {}
            for n,(operation,label) in enumerate((("cancel","Сплошной фон"),("back","02 · Орбита"),("save","02 · Орбита"))):
                name = f"editor-motif-{operation}.png"
                digest = old.sample_png(root/name,(20,32),25+n)
                captures[operation] = {"png":name,"label":label,"sha256":digest}
            proof = dict(boundInstance=4,cancelUnchanged=True,backUnchanged=True,savedMotif="02",
                         otherInstancesUnchanged=True,captures=captures)
            initial = dict(width=20,height=32)
            rows = _motif_editor_rows(root,self.src,initial,proof)
            self.assertEqual([r["id"] for r in rows], ["tasks-config-motif-cancel","tasks-config-motif-back","tasks-config-motif-save"])
            self.assertTrue(all(r["family"]=="configure" and r["theme"] is None for r in rows))
            proof["otherInstancesUnchanged"] = False
            with self.assertRaises(ValueError): _motif_editor_rows(root,self.src,initial,proof)
            proof["otherInstancesUnchanged"] = True
            captures["back"]["sha256"] = "0"*64
            with self.assertRaises(ValueError): _motif_editor_rows(root,self.src,initial,proof)

    def test_invalid_run_identifiers(self):
        for value in ("0","","x","1/2","01","1;echo"):
            with self.assertRaises(ValueError):
                new.run_id(value)


if __name__ == "__main__":
    unittest.main()
