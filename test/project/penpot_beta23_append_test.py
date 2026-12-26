"""Offline synthetic schema/negative tests; never use fixture as native evidence."""
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import uuid
import zipfile
import struct
import zlib

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts" / "project"))
import append_beta23 as app


def png(w,h,value):
    def chunk(name,data):
        return struct.pack(">I",len(data))+name+data+struct.pack(">I",zlib.crc32(name+data)&0xffffffff)
    return bytes.fromhex("89504e470d0a1a0a")+chunk(b"IHDR",struct.pack(">IIBBBBB",w,h,8,2,0,0,0))+chunk(
        b"IDAT",zlib.compress((b"\x00"+bytes((value,60,190))*w)*h))+chunk(b"IEND",b"")


class TestAppend(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.root=Path(self.temp.name)
        self.base=self.root/"base.penpot"
        fid=str(uuid.uuid4()); pg=str(uuid.uuid4())
        self.prefix=f"files/{fid}/"
        self.filemeta=f"files/{fid}.json"
        self.identity={"tag":app.TAG,"source":"a"*40,"recipe":"b"*40,"releaseKey":"c"*64}
        metadata={"id":fid,"name":"Fixture beta.22","features":["fdata/shape-data-type"]}
        with zipfile.ZipFile(self.base,"w") as z:
            z.writestr("manifest.json",app.encode({"type":"penpot/export-files","version":1,"files":[metadata]}))
            z.writestr(self.filemeta,app.encode(metadata))
            z.writestr(self.prefix+"pages/"+pg+".json",app.encode(dict(id=pg,name="Widgets beta.22",index=0)))
            z.writestr(self.prefix+"pages/"+pg+"/"+app.ROOT+".json",app.encode(dict(id=app.ROOT,shapes=[])))
            z.writestr("objects/archive.bin",b"old archive unchanged!")
        self.base_sha=app.digest(self.base)
        self.output=self.root/"output.penpot"; self.manifest=self.root/"manifest.json"
        self.captures={};self.receipts={}
        for profile in app.PROFILES:
            dims=(12,24) if profile in ("portrait","android") else (24,12)
            scenes=("home-default","schedule","absences","tasks","settings","welcome-1") if profile in ("portrait","android") else ("home","schedule")
            files={}
            for i,scene in enumerate(scenes):
                for j,mode in enumerate(app.MODES):
                    p=self.root/f"{profile}-{scene}-{mode}.png"
                    p.write_bytes(png(*dims,(i+1)*20+j*4))
                    files[f"{mode}/{scene}.png"]=(p,app.digest(p))
            self.captures[profile]=({"model":"SYNTHETIC","environment":"NOT native evidence"},dims,files)
            self.receipts[profile]={"sceneCount":len(files)}

    def tearDown(self):
        self.temp.cleanup()

    def run_append(self):
        return app.append(self.base,self.output,self.manifest,self.captures,self.receipts,
                          self.identity,expected_sha=self.base_sha)

    def test_exact_preservation_and_coverage(self):
        result=self.run_append()
        self.assertEqual(result["nativeImageCount"],40)
        self.assertEqual(result["newPages"],17)
        self.assertEqual(result["outputSHA256"],app.digest(self.output))
        self.assertEqual(result,json.loads(self.manifest.read_text()))
        with zipfile.ZipFile(self.base) as before, zipfile.ZipFile(self.output) as after:
            for n in before.namelist():
                if n not in ("manifest.json",self.filemeta):
                    self.assertEqual(after.read(n),before.read(n))
            for row in result["images"]:
                self.assertEqual(hashlib.sha256(after.read(f'objects/{row["objectId"]}.png')).hexdigest(),row["sha256"])
            self.assertIsNone(after.testzip())
        with self.assertRaises(ValueError): self.run_append()

    def test_hash_tamper_no_output(self):
        path,_=self.captures["portrait"][2]["light/home-default.png"]
        path.write_bytes(b"tamper")
        with self.assertRaisesRegex(ValueError,"Capture changed"):
            self.run_append()
        self.assertFalse(self.output.exists()); self.assertFalse(self.manifest.exists())

    def test_missing_dark_rejected(self):
        del self.captures["portrait"][2]["dark/home-default.png"]
        with self.assertRaisesRegex(ValueError,"Unpaired"):
            self.run_append()

    def test_missing_profile_rejected(self):
        del self.captures["tablet"]
        with self.assertRaisesRegex(ValueError,"All six"):
            self.run_append()

    def test_wrong_base_sha(self):
        self.base_sha="d"*64
        with self.assertRaisesRegex(ValueError,"Wrong Penpot base"):
            self.run_append()

    def test_unknown_new_route(self):
        with self.assertRaisesRegex(ValueError,"Unclassified"):
            app.group_for("unclassified-future-route")

    def test_full_verifier_wired(self):
        with patch.object(app,"git_head") as git, patch.object(app.importlib,"import_module") as load:
            capture=load.return_value
            capture.identity.return_value={"tag":app.TAG}
            capture.complete.side_effect=ValueError("native receipt invalid")
            with self.assertRaisesRegex(ValueError,"native receipt invalid"):
                app.verified_inputs(self.root,self.root,self.root,app.TAG,"a"*40,"b"*40,"c"*64)
            self.assertEqual(git.call_count,2)
            capture.complete.assert_called_once_with(self.root,self.root,{"tag":app.TAG},list(app.PROFILES))


if __name__=="__main__":
    unittest.main()
