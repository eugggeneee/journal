"""Content-identity invalidation and combined native fixture: fast deterministic checks."""
import plistlib
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"scripts/screenshots"))
import app_release
from app_prepare import inject


def git(root,*args):
    return subprocess.check_output(["git",*args],cwd=root,text=True).strip()


class Identity(unittest.TestCase):
    def test_beta17_fixture_opens_the_shell_and_preflight_keeps_the_whole_suite(self):
        import json
        from app_state_preflight import make
        from app_capture import scenes
        original=(ROOT/"scripts/screenshots/scenes.dart.in").read_text()
        legacy='{"version":3,"settings":{"followThemeIcon":false}}'
        complete=legacy[:-1]+',"grades":[],"absences":[],"marks":[],"tasks":[]}'
        for snapshot in (legacy,complete):
            harness=inject(original.replace(complete,snapshot),ROOT)
            data=json.loads(harness.split("'data_v1': '",1)[1].split("'",1)[0])
            self.assertEqual(data,json.loads(complete))
        from app_prepare import capture_clock
        self.assertEqual(capture_clock(ROOT),"2026-11-18T08:10:00Z")
        with tempfile.TemporaryDirectory() as legacy_app:
            self.assertEqual(capture_clock(legacy_app),"2026-11-18T11:10:00")
        host=make(ROOT)
        self.assertIn("final now = minskClock(journalNow());",host)
        self.assertIn("RestReason.saturdayNoLessons),'Возможно, выходной'",host)
        self.assertIn("await shot('$brightness/welcome-4');",host)
        self.assertIn("await focusShot('home-focus-schedule',",host)
        self.assertNotIn("client.postUrl",host)
        for scene in scenes(ROOT):
            self.assertIn(repr(scene),host)

    def test_only_complete_declared_recipe_closure_controls_reuse(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            git(root,"init","-q")
            for rel in app_release.INPUTS:
                name=rel+"/tool" if rel.startswith("scripts/") else rel
                file=root/name;file.parent.mkdir(exist_ok=True,parents=True);file.write_text(name)
            def commit():
                git(root,"add",".")
                git(root,"-c","user.name=test","-c","user.email=test@example.com","commit","-qm","fixture")
                return git(root,"rev-parse","HEAD")
            a=commit(); one=app_release.recipe_digest(root,a)
            (root/"README.md").write_text("documentation")
            b=commit(); two=app_release.recipe_digest(root,b)
            self.assertNotEqual(a,b);self.assertEqual(one,two)
            before=two
            for rel in app_release.INPUTS:
                name=rel+"/tool" if rel.startswith("scripts/") else rel
                (root/name).write_text("new-"+name)
                after=app_release.recipe_digest(root,commit())
                self.assertNotEqual(before,after,rel)
                before=after
            meta={"sha":"a"*40,"tag":"v2.0.0","channel":"stable","release_id":3,"assets":{"a":"sha256:"+"f"*64}}
            base=app_release.release_key(meta,two,"macos-26-intel")
            for k,v in (("sha","b"*40),("tag","v3.0.0"),("channel","beta"),("release_id",9),("assets",{"a":"sha256:"+"e"*64})):
                self.assertNotEqual(base,app_release.release_key({**meta,k:v},two,"macos-26-intel"))
            self.assertNotEqual(base,app_release.release_key(meta,two,"macos-15"))
            self.assertNotEqual(base,app_release.release_key(meta,after,"macos-26-intel"))

    def test_published_recipe_does_not_mix_app_only_and_historical_sources(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            git(root, "init", "-q")
            for rel in app_release.INPUTS:
                name = rel + "/tool" if rel.startswith("scripts/") else rel
                file = root/name; file.parent.mkdir(exist_ok=True, parents=True); file.write_text(name)
            def commit(label):
                git(root, "add", ".")
                git(root, "-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "-qm", label)
                return git(root, "rev-parse", "HEAD")
            historical = commit("historical")
            marker = root/app_release.LAYOUT_MARKER
            marker.write_text(app_release.APP_ONLY_LAYOUT + "\n")
            app_only = commit("app-only")
            choose = app_release.select_published_recipe
            self.assertIsNone(app_release.capture_layout(root, historical))
            self.assertEqual(app_release.capture_layout(root, app_only), app_release.APP_ONLY_LAYOUT)
            self.assertEqual(choose(root, app_only, app_only, event="workflow_dispatch", penpot=True), app_only)
            # Explicit artifact checks use the entire historical recipe, never a
            # current catalog, and are not publishable owner handoffs.
            for mode in ({"event":"pull_request"}, {"event":"workflow_dispatch", "artifacts_only":True},
                         {"event":"workflow_dispatch", "smoke":True}):
                self.assertEqual(choose(root, historical, app_only, **mode), historical)
                self.assertNotEqual(app_release.recipe_digest(root,historical),app_release.recipe_digest(root,app_only))
            for mode in ({"event":"workflow_dispatch"}, {"event":"release"},
                         {"event":"workflow_dispatch","artifacts_only":True,"penpot":True},
                         {"event":"workflow_dispatch","smoke":True,"resume_run":"12"}):
                with self.subTest(mode=mode), self.assertRaisesRegex(ValueError,"incompatible"):
                    choose(root, historical, app_only, **mode)
            (root/"README.md").write_text("no recipe drift")
            docs = commit("docs")
            self.assertEqual(choose(root, app_only, docs, event="workflow_dispatch", penpot=True), docs)
            (root/"scripts/screenshots/tool").write_text("actual route recipe drift")
            drift = commit("drift")
            with self.assertRaisesRegex(ValueError,"incompatible"):
                choose(root, app_only, drift, event="workflow_dispatch", penpot=True)
            self.assertEqual(choose(root, app_only, drift, event="pull_request"), app_only)
            self.assertEqual(choose(root, app_only, drift, event="release"), app_only)
            with self.assertRaisesRegex(ValueError,"incompatible"):
                choose(root,app_only,drift,event="release",penpot=True)
            marker.write_text("unknown-layout\n")
            unknown = commit("unrecognized marker")
            with self.assertRaisesRegex(ValueError,"Unreviewed"):
                choose(root,historical,unknown,event="pull_request")

    def test_same_phone_harness_preserves_every_palette_and_both_orientations(self):
        try:
            from palette_capture import fixture, capture_once
            import inspect
            clock=inspect.getclosurevars(capture_once).globals["capture_clock"]
            self.assertEqual(clock(ROOT),"2026-11-18T08:10:00Z")
        except ModuleNotFoundError as e:
            if e.name!="PIL": raise
            self.skipTest("Gallery package not installed")
        with tempfile.TemporaryDirectory() as tmp:
            app=Path(tmp);tests=app/"integration_test";tests.mkdir()
            source=inject((ROOT/"scripts/screenshots/scenes.dart.in").read_text(),ROOT)
            from app_states import inject as inject_additional
            p=tests/"journal_screens_test.dart";p.write_text(inject_additional(source,ROOT))
            info=app/"ios/Runner/Info.plist";info.parent.mkdir(parents=True)
            info.write_bytes(plistlib.dumps({}))
            fixture(app,["default"],True,keep_home_variants=True)
            paired=p.read_text()
            self.assertIn("for (final theme in AppPalette.choices)",paired)
            self.assertIn("registerPortrait(\"default\");",paired)
            self.assertIn("registerLandscape(\"default\");",paired)
            self.assertIn("await shot('$brightness/home-${theme.id}');",paired)
            wide=(tests/"journal_palette_landscape_test.dart").read_text()
            self.assertIn("orientation-probe",wide)
            self.assertIn("teacher-schedule",wide)
            self.assertIn("UIInterfaceOrientationLandscapeRight",plistlib.loads(info.read_bytes())["UISupportedInterfaceOrientations"])
