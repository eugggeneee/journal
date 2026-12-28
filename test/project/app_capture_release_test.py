"""Test exact source selection and fail-closed native app-only archives without a device."""
import json
from pathlib import Path
import tempfile
import unittest
import sys

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"scripts/screenshots"))
import app_capture as gallery
from app_prepare import inject, capture_artwork_variant, capture_artwork_args
from app_release import identify
from app_restore import restore

TAG="v1.1.1-beta.10"
SOURCE="a"*40
RECIPE="b"*40
KEY="1"*64


def release_state(tag=TAG,annotated=False):
    data={"tag_name":tag,"draft":False,"prerelease":"-beta." in tag,"published_at":"2026-12-01T00:00:00Z","id":13,
          "assets":[{"name":f"Journal-{tag}-{platform}.{ext}","state":"uploaded","digest":"sha256:"+"d"*64}
                    for platform,ext in (("android","apk"),("ios","ipa"))]}
    ref={"type":"commit","sha":SOURCE}
    return {"releases/tags/"+tag:data,"git/ref/tags/"+tag:{"object":{"type":"tag","sha":RECIPE} if annotated else ref},
            "git/tags/"+RECIPE:{"object":ref}}


class Published(unittest.TestCase):
    def test_exact_annotated_or_lightweight_and_stable_suffix(self):
        for tag,channel in ((TAG,"beta"),("v1.1.0.a2","stable")):
            for annotated in (False,True):
                state=release_state(tag,annotated)
                result=identify(channel,tag,SOURCE,state.__getitem__)
                self.assertEqual((result["tag"],result["sha"]),(tag,SOURCE))
                self.assertEqual(len(result["assets"]),2)
    def test_changed_tag_incomplete_assets_draft_and_wrong_channel_fail(self):
        bad=[]
        a=release_state(); a["releases/tags/"+TAG]["draft"]=True; bad.append(a)
        a=release_state(); a["releases/tags/"+TAG]["assets"].pop(); bad.append(a)
        a=release_state(); a["releases/tags/"+TAG]["assets"][0]["digest"]=""; bad.append(a)
        a=release_state(); a["git/ref/tags/"+TAG]["object"]["sha"]="e"*40; bad.append(a)
        a=release_state(); a["releases/tags/"+TAG]["prerelease"]=False; bad.append(a)
        for state in bad:
            with self.assertRaises(ValueError): identify("beta",TAG,SOURCE,state.__getitem__)
        with self.assertRaises(ValueError): identify("stable",TAG,"",release_state().__getitem__)
        with self.assertRaises(ValueError): identify("beta","../main","",release_state().__getitem__)
    def test_old_release_does_not_follow_latest(self):
        calls=[]
        data=release_state()
        def get(key): calls.append(key); return data[key]
        self.assertEqual(identify("beta",TAG,SOURCE,get)["tag"],TAG)
        self.assertNotIn("releases/latest",calls)
    def test_direct_and_dispatch_are_stable_only_and_no_untrusted_publish(self):
        entry=(ROOT/".github/workflows/screenshots.yml").read_text()
        self.assertIn("!github.event.release.prerelease",entry)
        self.assertIn("github.event.release.tag_name || inputs.release_tag",entry)
        self.assertIn("needs: [plan, assemble, android_gallery]",entry)
        self.assertIn("needs: [plan, capture]",entry)
        self.assertIn("needs: [plan, android]",entry)
        self.assertIn("github.ref == 'refs/heads/main'",entry)
        self.assertIn("needs.plan.outputs.smoke != 'true'",entry)


class Contract(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)
        self.raw=self.root/"inputs"
        (self.raw/"light").mkdir(parents=True)
        self.ident=gallery.identity(TAG,SOURCE,RECIPE,KEY,"portrait",True)
    def sample(self):
        # Synthetic pixels are used only to exercise the parser/manifest, never presented as native examples.
        try:
            from PIL import Image,ImageDraw
        except ModuleNotFoundError:
            self.skipTest("Native decoder tests require Pillow")
        im=Image.new("RGB",gallery.SIZES["portrait"],"white")
        ImageDraw.Draw(im).rectangle((200,400,850,1800),fill="navy")
        im.save(self.raw/"light/home-default.png")
        (self.raw/"device.json").write_text(json.dumps({"model":"iPhone 17","environment":"iOS Simulator","os":"26.2"}))
        (self.raw/"proof.json").write_text(json.dumps({"tag":TAG,"sourceSHA":SOURCE,"recipeSHA":RECIPE,"model":"iPhone 17",
            "bundleID":"eugggeneee.journal","runtime":"com.apple.CoreSimulator.SimRuntime.iOS-26-2",
            "method":"simctl io after settled app test callback","udid":"0"*36,"installedSHA256":{k:"f"*64 for k in ("Info.plist","Runner","App")},
            **({"artworkVariant": capture_artwork_variant(ROOT)} if capture_artwork_variant(ROOT) is not None else {})}))
    def test_plan_and_tagged_fixture_states(self):
        catalog=gallery.scenes(ROOT)
        from app_states import extra_scenes
        self.assertEqual(len(catalog),66+len(extra_scenes(ROOT)))
        self.assertTrue({"notifications","weekend-strip"} <= set(catalog))
        self.assertEqual(sorted(len(gallery.required(ROOT,p,False)) for p in gallery.DIRS),[10,10,10,10,2*len(catalog),2*len(catalog)])
        self.assertTrue(any(c!=c.lower() for c in catalog))
        self.assertNotIn("lock-screen",catalog)
        fixture=inject((ROOT/"scripts/screenshots/scenes.dart.in").read_text(),ROOT)
        self.assertNotIn("WidgetSettingsPage",fixture)
        self.assertFalse(any("widget" in scene.lower() for scene in catalog))
        for word in ("sundayCell","'$brightness/notifications'","JOURNAL_APP_SMOKE"):
            self.assertIn(word,fixture)
        self.assertLess(fixture.index("await tester.tap(sundayCell.first)"),fixture.index("await shot('$brightness/weekend-strip')"))
    def test_capture_artwork_is_explicit_only_for_supported_source(self):
        old = self.root / "historical"
        old.mkdir()
        self.assertIsNone(capture_artwork_variant(old))
        self.assertEqual(capture_artwork_args(old), [])
        artwork = old / "lib/ui/kit/foundation/journal_artwork.dart"
        artwork.parent.mkdir(parents=True)
        artwork.write_text("const int variant = int.fromEnvironment('JOURNAL_ARTWORK_VARIANT');")
        self.assertEqual(capture_artwork_variant(old), 0)
        self.assertEqual(capture_artwork_args(old), ["--dart-define=JOURNAL_ARTWORK_VARIANT=0"])
        self.sample()
        # A smoke archive is authentic only when its explicit art seed matches.
        for bogus in (None, True, 1, "0"):
            with self.subTest(bogus=bogus), self.assertRaises(ValueError):
                proof = json.loads((self.raw / "proof.json").read_text())
                proof["artworkVariant"] = bogus
                (self.raw / "proof.json").write_text(json.dumps(proof))
                gallery.seal(self.raw, self.root / "invalid", old, self.ident)
        proof["artworkVariant"] = 0
        (self.raw / "proof.json").write_text(json.dumps(proof))
        gallery.seal(self.raw, self.root / "valid", old, self.ident)
        self.assertEqual(gallery.verify(self.root / "valid", old, self.ident)["sceneCount"], 1)
        artwork.write_text("Unsupported random artwork source")
        with self.assertRaises(ValueError): capture_artwork_args(old)
        for script in ("record.py", "palette_capture.py", "android_app.py"):
            self.assertIn("*capture_artwork_args(app)", (ROOT / "scripts/screenshots" / script).read_text())
        # Release builds deliberately do not define a fixed decoration.
        self.assertNotIn("JOURNAL_ARTWORK_VARIANT", (ROOT / ".github/workflows/release.yml").read_text())
    def test_exact_part_can_be_verified_after_copy_but_never_relabelled(self):
        self.sample(); out=self.root/"ios/portrait"
        gallery.seal(self.raw,out,ROOT,self.ident)
        self.assertEqual(gallery.verify(out,ROOT,self.ident)["sceneCount"],1)
        for field in ("tag","source","recipe","releaseKey","scope"):
            fake={**self.ident,field:"different"}
            with self.assertRaises((ValueError,FileNotFoundError)):
                gallery.verify(out,ROOT,fake)
        with (out/"light/home-default.png").open("ab") as f: f.write(b"x")
        with self.assertRaises(ValueError): gallery.verify(out,ROOT,self.ident)
    def test_partial_or_wrong_size_not_sealed(self):
        self.sample()
        with self.assertRaises(ValueError): gallery.seal(self.raw,self.root/"full",ROOT,{**self.ident,"scope":"full"})
        png=self.raw/"light/home-default.png"
        b=bytearray(png.read_bytes()); b[19]=12; png.write_bytes(b)
        with self.assertRaises(ValueError): gallery.seal(self.raw,self.root/"bad",ROOT,self.ident)
        self.assertFalse((self.root/"bad").exists())
    def test_unknown_files_links_extra_dirs_and_model_fail(self):
        self.sample()
        link=self.raw/"alias"; link.symlink_to(self.raw/"device.json")
        with self.assertRaises(ValueError): gallery.seal(self.raw,self.root/"bad",ROOT,self.ident)
        link.unlink()
        (self.raw/"unexpected-dir").mkdir()
        with self.assertRaises(ValueError): gallery.seal(self.raw,self.root/"bad",ROOT,self.ident)
        (self.raw/"unexpected-dir").rmdir()
        (self.raw/"unrelated.png").write_bytes(b"x")
        with self.assertRaises(ValueError): gallery.seal(self.raw,self.root/"bad",ROOT,self.ident)
        (self.raw/"unrelated.png").unlink()
        (self.raw/"device.json").write_text('{"model":"iPhone 16","environment":"iOS Simulator","os":"26.2"}')
        with self.assertRaises(ValueError): gallery.seal(self.raw,self.root/"bad",ROOT,self.ident)
    def test_one_good_platform_is_not_a_complete_smoke(self):
        self.sample(); out=self.root/"originals"
        gallery.seal(self.raw,out/"ios/portrait",ROOT,self.ident)
        with self.assertRaises(ValueError): gallery.complete(out,ROOT,self.ident,["portrait","android"])
    def test_checkpoint_event_separates_release_tag_from_current_main_recipe(self):
        from app_restore import trusted_run
        repo="owner/journal"
        event={"event":"release","path":".github/workflows/screenshots.yml",
               "head_repository":{"full_name":repo},"head_branch":TAG,"head_sha":SOURCE}
        self.assertNotEqual(SOURCE,RECIPE)
        trusted=lambda e:trusted_run(e,repo,TAG,SOURCE,RECIPE)
        self.assertTrue(trusted(event))
        self.assertTrue(trusted({**event,"head_branch":None}))
        self.assertTrue(trusted({**event,"event":"workflow_dispatch","head_branch":"main","head_sha":RECIPE}))
        for invalid in ({"event":"pull_request"},{"head_repository":{"full_name":"fork/journal"}},
                        {"head_sha":RECIPE},{"head_branch":"v0.0.1"},{"path":"unverified.yml"},
                        {"event":"workflow_dispatch"}):
            self.assertFalse(trusted({**event,**invalid}))

    def test_no_checkpoint_does_not_contact_services(self):
        self.assertFalse(restore("","portrait",ROOT,self.root/"none",False))
        with self.assertRaises(ValueError): restore("../7","portrait",ROOT,self.root/"none",False)
    def test_release_source_smoke_and_full_are_not_equivalent(self):
        self.assertNotEqual(gallery.identity(TAG,SOURCE,RECIPE,KEY,"portrait",True),
                            gallery.identity(TAG,SOURCE,RECIPE,KEY,"portrait",False))
        with self.assertRaises(ValueError): gallery.identity(TAG,"bad",RECIPE,KEY,"portrait",False)
