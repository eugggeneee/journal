"""Fail-closed isolation of new app captures from ordinary publication."""
import os
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/screenshots'))
import app_capture as cap
import app_home_supplement as h
import app_supplement_identity as s


class ScopeTest(unittest.TestCase):
    recipe='e'*40
    def test_exact_disjoint_key_and_scope(self):
        keys={s.key(self.recipe,i) for i in range(5)};self.assertEqual(len(keys),5)
        for i in range(5):
            with patch.dict(os.environ,{s.ENV:str(i)}):
                key=s.key(self.recipe,i)
                for profile in ('portrait','android'):
                    ident=cap.identity(s.TAG,s.SOURCE,self.recipe,key,profile,False)
                    self.assertEqual(ident['scope'],f'motif-supplement-{i}')
                    self.assertEqual(cap.required(ROOT,profile,False),h.required(i))
                self.assertEqual(set(cap.scenes(ROOT)),set(h.scenes(i)))
    def test_wrong_source_key_profile_smoke_or_shard_rejected(self):
        with patch.dict(os.environ,{s.ENV:'0'}):
            args=(s.TAG,s.SOURCE,self.recipe,s.key(self.recipe,0),'portrait',False)
            for alt in (('v1.1.1-beta.26',*args[1:]),(args[0],'a'*40,*args[2:]),(*args[:3],s.key(self.recipe,1),*args[4:]),(*args[:4],'ipad',False),(*args[:5],True)):
                with self.assertRaises(ValueError):cap.identity(*alt)
        with patch.dict(os.environ,{s.ENV:'5'}):
            with self.assertRaises(ValueError):s.shard()
    def test_ordinary_gallery_identity_unchanged(self):
        with patch.dict(os.environ,{},clear=True):
            ident=cap.identity(s.TAG,s.SOURCE,self.recipe,'a'*64,'portrait',False)
            self.assertEqual(ident['scope'],'full')
            self.assertFalse(s.proof_fields(ROOT))
            self.assertIsNone(s.shard())

if __name__=='__main__':unittest.main()
