"""Receipt trust-boundary tests; separate from actual native renderer tests."""
import copy
import hashlib
import json
from pathlib import Path
import shutil
import stat
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts/project"))
import penpot_native_receipts as receipts


SOURCE = "f" * 40
REPO = "eugggeneee/journal"
TAG = "v1.1.1-beta.24"
RUN = 200
RID = 333
T1 = "2026-12-26T13:00:00Z"
T2 = "2026-12-26T13:01:00Z"
T3 = "2026-12-26T13:02:00Z"
T4 = "2026-12-26T13:03:00Z"
T5 = "2026-12-26T13:04:00Z"
T6 = "2026-12-26T13:05:00Z"
T7 = "2026-12-26T13:06:00Z"
T8 = "2026-12-26T13:07:00Z"


def completed_step(name, start, end):
    return dict(name=name, status="completed", conclusion="success",
                started_at=start, completed_at=end)


def metadata():
    repo = dict(id=RID, full_name=REPO)
    jobs = []
    artifacts = []
    for index, (_, job, prefix, apple) in enumerate(receipts.DEVICES.values()):
        steps = receipts.APPLE if apple else receipts.ANDROID
        windows = [(T1, T2), (T2, T3), (T3, T4)][-len(steps):]
        jobs.append(dict(id=700 + index, name=job, run_id=RUN, head_sha=SOURCE,
                         workflow_name="Release", run_attempt=1 if index < 2 else 2,
                         status="completed", conclusion="success", started_at=T1, completed_at=T5,
                         steps=[completed_step(n, a, b) for n, (a, b) in zip(steps, windows)]))
        artifacts.append(dict(id=900 + index, name=f"{prefix}-{RUN}",
                              expired=False, created_at=T4, size_in_bytes=10,
                              digest="sha256:" + "1" * 64, workflow_run=dict(
                                  id=RUN, head_sha=SOURCE, head_branch="main",
                                  repository_id=RID, head_repository_id=RID)))
    jobs.append(dict(id=999, name="Публикация релиза", run_id=RUN, head_sha=SOURCE,
                     workflow_name="Release", run_attempt=2, status="completed",
                     conclusion="success", started_at=T5, completed_at=T8, steps=[
                         completed_step("Создать релиз и приложить файлы", T6, T8)]))
    run = dict(id=RUN, name="Release", head_sha=SOURCE, workflow_id=88,
               head_branch="main", status="completed", conclusion="success", path=".github/workflows/release.yml",
               event="workflow_dispatch", repository=repo, head_repository=repo, run_attempt=2,
               referenced_workflows=[dict(path=f"{REPO}/.github/workflows/widget-probes.yml@{SOURCE}", sha=SOURCE)])
    rel = dict(id=42, tag_name=TAG, prerelease=True, draft=False, published_at=T7,
               assets=[dict(name=f"Journal-{TAG}-{p}.{e}", size=100,
                            state="uploaded", digest="sha256:" + "b" * 64)
                       for p, e in (("android", "apk"), ("ios", "ipa"))])
    return dict(run=run, release=rel, ref=dict(ref=f"refs/tags/{TAG}", object=dict(type="commit", sha=SOURCE)),
                jobs=dict(total_count=len(jobs), jobs=jobs),
                artifacts=dict(total_count=len(artifacts), artifacts=artifacts))


def gather(data):
    routes = {
        f"releases/tags/{TAG}": "release", f"git/ref/tags/{TAG}": "ref",
        f"actions/runs/{RUN}": "run",
        f"actions/runs/{RUN}/jobs?filter=latest&per_page=100": "jobs",
        f"actions/runs/{RUN}/artifacts?per_page=100": "artifacts",
    }
    return receipts.gather_receipt(lambda path: data[routes[path]], REPO, RUN, TAG, SOURCE)


class MetadataTests(unittest.TestCase):
    def test_retained_native_jobs_from_prior_attempt_are_valid(self):
        plan = gather(metadata())
        self.assertEqual(plan["sourceRevision"], SOURCE)
        self.assertEqual(plan["releaseId"], 42)
        self.assertEqual([a["jobAttempt"] for a in plan["artifacts"]], [1, 1, 2, 2])
        self.assertEqual([a["id"] for a in plan["artifacts"]], list(range(900, 904)))

    def test_fail_closed_on_wrong_source_or_release(self):
        for desc, mutate in [
            ("tag elsewhere", lambda d: d["ref"]["object"].update(sha="e" * 40)),
            ("draft", lambda d: d["release"].update(draft=True)),
            ("missing publish date", lambda d: d["release"].update(published_at=None)),
            ("wrong publication time", lambda d: d["release"].update(published_at=T1)),
            ("missing binary", lambda d: d["release"]["assets"].pop()),
            ("missing binary digest", lambda d: d["release"]["assets"][0].update(digest="")),
            ("wrong run", lambda d: d["run"].update(head_sha="e" * 40)),
            ("wrong path", lambda d: d["run"].update(path=".github/workflows/fake.yml")),
            ("wrong reuse source", lambda d: d["run"]["referenced_workflows"][0].update(sha="e" * 40)),
            ("failed run", lambda d: d["run"].update(conclusion="failure")),
            ("foreign workflow ref", lambda d: d["run"].update(referenced_workflows=[])),
        ]:
            with self.subTest(desc=desc):
                data = metadata()
                mutate(data)
                with self.assertRaises((ValueError, KeyError)):
                    gather(data)

    def test_fail_closed_on_incomplete_or_conflicting_proof(self):
        for desc, mutate in [
            ("skipped verifier", lambda d: d["jobs"]["jobs"][0]["steps"][-2].update(conclusion="skipped")),
            ("failed native job", lambda d: d["jobs"]["jobs"][0].update(conclusion="failure")),
            ("wrong job commit", lambda d: d["jobs"]["jobs"][0].update(head_sha="e" * 40)),
            ("missing job", lambda d: d["jobs"]["jobs"].pop(0)),
            ("truncated artifact listing", lambda d: d["artifacts"].update(total_count=100)),
            ("expired artifact", lambda d: d["artifacts"]["artifacts"][0].update(expired=True)),
            ("wrong origin", lambda d: d["artifacts"]["artifacts"][0]["workflow_run"].update(repository_id=17)),
            ("partial instead of full", lambda d: d["artifacts"]["artifacts"][0].update(name="widget-v2-ios-partial-iPhone-200")),
            ("wrong upload window", lambda d: d["artifacts"]["artifacts"][0].update(created_at=T8)),
            ("wrong digest", lambda d: d["artifacts"]["artifacts"][0].update(digest="sha256:abc")),
            ("wrong artifact run", lambda d: d["artifacts"]["artifacts"][0]["workflow_run"].update(id=7)),
            ("missing artifact", lambda d: d["artifacts"]["artifacts"].pop(0)),
            ("duplicate name from earlier retry", self.duplicate_artifact),
        ]:
            with self.subTest(desc=desc):
                data = metadata()
                mutate(data)
                with self.assertRaises((ValueError, KeyError)):
                    gather(data)

    @staticmethod
    def duplicate_artifact(data):
        node = copy.deepcopy(data["artifacts"]["artifacts"][0])
        node["id"] += 500
        data["artifacts"]["artifacts"].append(node)
        data["artifacts"]["total_count"] += 1


class ArchiveTests(unittest.TestCase):
    def test_unsafe_zip_members_cannot_escape(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for names in [
                ["../escape"], ["/iPhone/x"], ["iPhone/../x"], ["iPhone//x"],
                ["iPhone\\x"], ["pixel_6/x"], ["iPhone/A", "iPhone/a"], ["iPhone/x", "iPhone/x/y"],
            ]:
                with self.subTest(names=names):
                    path = root / "bad.zip"
                    with zipfile.ZipFile(path, "w") as archive:
                        for name in names:
                            archive.writestr(name, b"test")
                    with zipfile.ZipFile(path) as archive, self.assertRaises(ValueError):
                        receipts.archive_entries(archive, "iPhone")
            symlink = zipfile.ZipInfo("iPhone/target")
            symlink.external_attr = (stat.S_IFLNK | 0o777) << 16
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr(symlink, b"../../escape")
            with zipfile.ZipFile(path) as archive, self.assertRaises(ValueError):
                receipts.archive_entries(archive, "iPhone")

    def test_digest_size_and_extracted_bytes_bound_to_archive(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = root / "archives/900.zip"
            path.parent.mkdir()
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr("iPhone/a", "hello")
            entry = dict(id=900, device="iPhone", size=path.stat().st_size,
                         digest="sha256:" + receipts.digest_file(path))
            receipts.extract(path, root, entry)
            self.assertEqual(receipts.verify_files(root, entry), root / "iPhone")
            (root / "iPhone/a").write_text("bye!!")
            with self.assertRaisesRegex(ValueError, "Changed artifact member"):
                receipts.verify_files(root, entry)
            (root / "iPhone/a").write_text("hello")
            (root / "iPhone/extra").touch()
            with self.assertRaisesRegex(ValueError, "missing or extra"):
                receipts.verify_files(root, entry)
            forged = dict(entry, digest="sha256:" + "0" * 64)
            with self.assertRaisesRegex(ValueError, "Wrong archive digest"):
                receipts.verify_files(root, forged)

    def test_strict_json(self):
        for data in ['{"sha": "a", "sha": "b"}', '{"width": NaN}']:
            with self.subTest(data=data), self.assertRaises(ValueError):
                receipts.parse_json(data)


class ManifestTests(unittest.TestCase):
    def test_manifest_rebuilt_in_isolation_and_compared(self):
        with tempfile.TemporaryDirectory() as tmp:
            device = Path(tmp) / "iPhone"
            device.mkdir()
            path = device / "manifest.json"
            original = b'{"sha": "' + SOURCE.encode() + b'", "captures": []}'
            path.write_bytes(original)

            def oracle(folder, revision):
                self.assertNotEqual(folder, device)
                self.assertEqual(folder.name, device.name)
                (folder / "manifest.json").write_text(json.dumps(dict(sha=revision, captures=[])))

            with patch.object(receipts, "verify_native", side_effect=oracle):
                self.assertEqual(receipts.verified_manifest(device, SOURCE)["sha"], SOURCE)
            self.assertEqual(path.read_bytes(), original)
            with patch.object(receipts, "verify_native", side_effect=lambda f, s:
                              (f / "manifest.json").write_text(json.dumps(dict(sha=s, captures=[{}])))):
                with self.assertRaisesRegex(ValueError, "contradicts"):
                    receipts.verified_manifest(device, SOURCE)
            self.assertEqual(path.read_bytes(), original)
            with self.assertRaisesRegex(ValueError, "Wrong native manifest source"):
                receipts.verified_manifest(device, "f" * 39 + "a")

    def test_normalized_rows_keep_supplemental_path_and_surface_identity(self):
        # The source oracle is independently tested in widget_probe_v2_test.py.
        # This small synthetic fixture tests only transport/normalized mapping.
        plan = gather(metadata())
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            archives = {}
            manifests = {}
            for entry in plan["artifacts"]:
                dev = entry["device"]
                png = b"transport test only"
                row = dict(id="now-small-light", kind="now", family="small", fixture="showcase",
                           settings={"rooms": True}, renderMode="full", textScale="normal",
                           pixels=[100, 100], sha256=hashlib.sha256(png).hexdigest(),
                           renderer="SwiftUI-ImageRenderer")
                supplemental = dict(id="now-config-activity", kind="now", family="configure",
                                    png="configure/now.png", fixture="showcase-system-clock",
                                    pixels=[1080, 2400], sha256=row["sha256"],
                                    renderer="AVD-Production-Configure-Activity")
                manifest = dict(sha=SOURCE, captures=[row], supplemental=[supplemental] if "pixel" in dev else [])
                manifests[dev] = manifest
                archive = base / f"{entry['id']}.zip"
                with zipfile.ZipFile(archive, "w") as zipout:
                    zipout.writestr(f"{dev}/manifest.json", json.dumps(manifest))
                    zipout.writestr(f"{dev}/{row['id']}.png", png)
                    if "pixel" in dev:
                        zipout.writestr(f"{dev}/{supplemental['png']}", png)
                entry.update(size=archive.stat().st_size, digest="sha256:" + receipts.digest_file(archive))
                archives[entry["id"]] = archive

            def oracle(folder, source):
                (folder / "manifest.json").write_text(json.dumps(manifests[folder.name]))

            with patch.object(receipts, "verify_native", side_effect=oracle):
                root = base / "out"
                receipts.materialize(root, plan, lambda i, p: shutil.copyfile(archives[i], p))
                rows, saved = receipts.verified_widget_inputs(root, SOURCE)
                self.assertEqual(len(rows), 6)
                configs = [r for r in rows if r["kind"] == "configuration"]
                self.assertEqual({r["profile"] for r in configs}, {"pixel", "tablet"})
                self.assertEqual({r["widgetKind"] for r in configs}, {"now"})
                self.assertTrue(all(r["path"].parent.name == "configure" for r in configs))
                self.assertEqual(saved, plan)
                with self.assertRaisesRegex(ValueError, "already exists"):
                    receipts.materialize(root, plan, lambda i, p: shutil.copyfile(archives[i], p))


if __name__ == "__main__":
    unittest.main()
