"""Exercise the actual git publication transaction against a disposable local remote only."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from contextlib import contextmanager
import shutil

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/"scripts/screenshots"))
import app_archive as ar

REPO="example/offline-screens-test"
TAG="v1.1.1-beta.10"
SOURCE="a"*40
RECIPE="b"*40
META={"channel":"beta","tag":TAG,"sha":SOURCE,"release_id":3,"assets":{"a":"sha256:"+"d"*64}}
DIGEST="2"*64
KEY=ar.release_key(META,DIGEST,"macos-26-intel")


class Transaction(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name)
        self.app=self.root/"app"
        (self.app/"assets/icons").mkdir(parents=True)
        (self.app/"assets/icons/icons.json").write_text('["default"]')
        self.originals=self.root/"originals"
        for profile in ("ios/portrait","android/portrait"):
            d=self.originals/profile;d.mkdir(parents=True)
            (d/"capture.json").write_text(json.dumps({"files":{"light/scene.png":"0"*64}}))
        self.pack=self.root/"pack"
        self.pack.mkdir();(self.pack/"manifest.json").write_text(json.dumps({"tag":TAG}))
        (self.pack/"build.json").write_text('{"rebuiltAt":"run-A"}')
        bare=self.root/"remote.git"
        self.remote=bare
        ar.git("init","-q","--bare","-b","screenshots",str(bare))
        seed=self.root/"seed"
        ar.git("init","-q","-b","screenshots",str(seed))
        (seed/"pack/stable").mkdir(parents=True)
        (seed/"pack/stable/manifest.json").write_text('{"tag":"v1.0.0"}')
        (seed/"pack/README.md").write_text("old")
        ar.git("add",".",cwd=seed)
        ar.git("-c","user.name=test","-c","user.email=test@example.com","commit","-qm","seed",cwd=seed)
        ar.git("push","-q",str(bare),"HEAD:refs/heads/screenshots",cwd=seed)
        self.env={"TAG":TAG,"SOURCE_SHA":SOURCE,"RECIPE_SHA":RECIPE,"RELEASE_KEY":KEY,"GALLERY_CHANNEL":"beta",
                  "LANDSCAPE":"false","GITHUB_STEP_SUMMARY":str(self.root/"summary"),"GITHUB_REPOSITORY":REPO,
                  "RECIPE_DIGEST":DIGEST,"CAPTURE_RUNNER":"macos-26-intel","GIT_CONFIG_COUNT":"1","GIT_CONFIG_KEY_0":f"url.{bare.as_uri()}.insteadOf",
                  "GIT_CONFIG_VALUE_0":f"https://github.com/{REPO}.git","GIT_ALLOW_PROTOCOL":"file"}
        self.envpatch=patch.dict(os.environ,self.env);self.envpatch.start();self.addCleanup(self.envpatch.stop)
    def run_publish(self,name,latest=TAG,complete=True,meta=None,do_publish=True):
        check=patch.object(ar,"complete",return_value={}) if complete else patch.object(ar,"complete",side_effect=ValueError("incomplete"))
        with check,patch.object(ar,"recipe_digest",return_value=DIGEST),patch.object(ar,"validate_publication",return_value=True),patch.object(ar,"identify",return_value=META,side_effect=meta),patch.object(ar,"latest",return_value=latest):
            with patch("android_gallery.validate"):
                before=self.head()
                repo=self.root/name
                receipt=ar.stage(self.originals,self.pack,self.app,repo,self.pack)
                self.assertEqual(self.head(),before)  # generation never writes the remote.
                if not receipt['changed'] or not do_publish: return receipt
                ar.git("-c","user.name=Owner","-c","user.email=owner@example.com","commit","-qm","owner reviewed",cwd=repo)
                handoff=self.root/(name+'-handoff'); handoff.mkdir()
                for path,key in ((self.originals,'originals'),(self.pack,'pack'),(self.pack,'android')):
                    shutil.copytree(path,handoff/key)
                @contextmanager
                def trusted(*args):
                    yield receipt,handoff
                # Exercise a local owner invocation even when unittest itself runs in Actions.
                # This is a disposable file:// remote with no access to the actual repository.
                with patch.dict(os.environ, {'GITHUB_ACTIONS': 'false'}),patch.object(ar,'authenticated_handoff',trusted),patch.object(ar,'owner_account',return_value={'owner@example.com'}):
                    ar.owner_publish(1,self.root/'archive.zip',self.app,repo)
                return receipt
    def head(self):
        return ar.git("rev-parse","refs/heads/screenshots",cwd=self.remote)
    def test_complete_stage_alone_never_creates_commit_or_remote_update(self):
        initial=self.head()
        receipt=self.run_publish('staged',do_publish=False)
        self.assertTrue(receipt['changed'])
        self.assertEqual(self.head(),initial)
        self.assertEqual(ar.git('rev-parse','HEAD',cwd=self.root/'staged'),initial)
        self.assertEqual(ar.git('write-tree',cwd=self.root/'staged'),receipt['tree'])

    def test_actions_cannot_invoke_owner_publication(self):
        initial=self.head()
        with patch.dict(os.environ,{'GITHUB_ACTIONS':'true'}),self.assertRaisesRegex(ValueError,'Actions cannot'):
            ar.owner_publish(1,self.root/'archive.zip',self.app,self.root/'unused')
        self.assertEqual(self.head(),initial)

    def test_local_handoff_uses_authenticated_landscape_not_import_environment(self):
        layout=(ar.legacy_pack.LANDSCAPE,ar.legacy_pack.SCHEMA)
        for marker,wide,schema in (('true',True,'gallery-v6-compact'),('false',False,'gallery-v4')):
            with ar.handoff_environment({'release':ar.plan(),'landscape':marker}):
                self.assertEqual((ar.legacy_pack.LANDSCAPE,ar.legacy_pack.SCHEMA),(wide,schema))
            self.assertEqual((ar.legacy_pack.LANDSCAPE,ar.legacy_pack.SCHEMA),layout)

    def test_partial_refuses_without_moving_remote(self):
        initial=self.head()
        with self.assertRaises(ValueError): self.run_publish("partial",complete=False)
        self.assertEqual(self.head(),initial)
    def test_same_key_noop_corrupt_retry_refused_and_channel_readme_current(self):
        self.run_publish("one")
        initial=self.head()
        self.assertIn(TAG,ar.git("show","HEAD:pack/README.md",cwd=self.remote))
        self.assertIn("v1.0.0",ar.git("show","HEAD:pack/README.md",cwd=self.remote))
        active=ar.git("show","HEAD:app-screens/channels/beta.json",cwd=self.remote)
        self.assertEqual(json.loads(active)["galleryTree"],ar.tree(self.remote,"HEAD","pack/beta"))
        self.assertTrue(ar.archived(self.remote,"HEAD",ar.plan()))
        (self.pack/"build.json").write_text('{"rebuiltAt":"run-B"}')
        self.run_publish("again")
        self.assertEqual(self.head(),initial)
        self.assertIn("run-A",ar.git("show","HEAD:pack/beta/build.json",cwd=self.remote))
        self.assertTrue(ar.archived(self.remote,"HEAD",{**ar.plan(),"recipe":"f"*40}))
        (self.originals/"android/portrait/capture.json").write_text(json.dumps({"files":{"light/scene.png":"5"*64}}))
        with self.assertRaisesRegex(ValueError,"conflicts"): self.run_publish("changed")
        self.assertEqual(self.head(),initial)
    def test_superseded_release_is_archived_without_moving_pointer(self):
        self.run_publish("old",latest="v1.1.1-beta.11")
        self.assertTrue(ar.archived(self.remote,"HEAD",ar.plan()))
        self.assertFalse(ar.tree(self.remote,"HEAD","app-screens/channels/beta.json") and
                         subprocess.run(["git","cat-file","-e","HEAD:app-screens/channels/beta.json"],cwd=self.remote,stderr=subprocess.DEVNULL).returncode==0)
        self.assertEqual(ar.git("show","HEAD:pack/README.md",cwd=self.remote),"old")
    def test_current_tag_cannot_move_backward_to_older_recipe(self):
        self.run_publish("new")
        env={**ar.plan(),"recipe":"e"*40}
        self.assertFalse(ar.may_promote(self.remote,"HEAD",env,META,lambda path: {"status":"behind"}))
        self.assertFalse(ar.may_promote(self.remote,"HEAD",env,META,lambda path: {"status":"diverged"}))
        self.assertTrue(ar.may_promote(self.remote,"HEAD",env,META,lambda path: {"status":"ahead"}))
        with self.assertRaises(ValueError):
            ar.may_promote(self.remote,"HEAD",{**env,"source":"9"*40},META)


    def test_release_binaries_or_tag_changed_during_staging_are_not_pushed(self):
        for index,change in enumerate(({"release_id":4},{"sha":"e"*40},{"assets":{"a":"sha256:"+"e"*64}})):
            initial=self.head()
            with self.assertRaisesRegex(ValueError,"changed before owner handoff"):
                self.run_publish(f"retag{index}",meta=[META,{**META,**change}])
            self.assertEqual(self.head(),initial)
            self.assertFalse(ar.archived(self.remote,"HEAD",ar.plan()))
