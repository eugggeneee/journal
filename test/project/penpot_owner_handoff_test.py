"""Exercise exact owner staging and LFS-pointer handling on a temporary Git repository."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/project'))
import penpot_owner_handoff as handoff


@unittest.skipUnless(shutil.which('git-lfs'),'git-lfs required for real pointer staging')
class PenpotOwnerTest(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name);self.repo=self.root/'repo';self.repo.mkdir()
        self.git('init','-q');self.git('config','user.name','Owner');self.git('config','user.email','owner@example.com')
        self.git('lfs','install','--local');(self.repo/handoff.DIR).mkdir(parents=True)
        (self.repo/handoff.DIR/'base.txt').write_text('history unchanged\n');self.git('add','.');self.git('commit','-qm','seed')
        self.files=self.root/'verified';self.files.mkdir()
        for name in handoff.NAMES:(self.files/name).write_bytes((name+'\n').encode())
        self.data=dict(base=self.git('rev-parse','HEAD'),files=handoff.file_records(self.files))

    def git(self,*args):return subprocess.check_output(['git',*args],cwd=self.repo,text=True).strip()

    def test_staged_exact_pointer_and_preserved_history(self):
        self.assertTrue(handoff.stage_records(self.repo,self.data,self.files))
        self.assertEqual(self.git('rev-parse','HEAD'),self.data['base'])
        tree=self.git('write-tree');self.assertTrue(handoff.tracked_matches(self.repo,tree,self.data['files']))
        self.assertEqual((self.repo/handoff.DIR/'base.txt').read_text(),'history unchanged\n')
        self.git('commit','-qm','owner reviewed');new={**self.data,'base':self.git('rev-parse','HEAD')}
        self.assertFalse(handoff.stage_records(self.repo,new,self.files))
        (self.files/handoff.NAMES[0]).write_bytes(b'different')
        with self.assertRaisesRegex(ValueError,'overwrite'):
            handoff.stage_records(self.repo,{**new,'files':handoff.file_records(self.files)},self.files)

    def test_wrong_base_or_dirty_checkout_rejected(self):
        with self.assertRaises(ValueError):handoff.stage_records(self.repo,{**self.data,'base':'a'*40},self.files)
        (self.repo/'unrelated.txt').write_text('do not touch')
        with self.assertRaises(ValueError):handoff.stage_records(self.repo,self.data,self.files)
        self.assertEqual((self.repo/'unrelated.txt').read_text(),'do not touch')

    def test_owner_identity_and_no_coauthors(self):
        from owner_artifact import check_owner_commit
        check_owner_commit(self.repo,{'owner@example.com'})
        with self.assertRaises(ValueError):check_owner_commit(self.repo,{'else@example.com'})
        self.git('commit','--allow-empty','-qm','new\n\nCo-authored-by: Agent <agent@example.com>')
        with self.assertRaises(ValueError):check_owner_commit(self.repo,{'owner@example.com'})


class WorkflowPolicyTest(unittest.TestCase):
    def test_base_workflow_read_only_and_explicit_deprecated_flag(self):
        workflow=(ROOT/'.github/workflows/penpot-beta27.yml').read_text()
        for expected in ('contents: read','owner_handoff:', 'inputs.owner_handoff', 'LEGACY_PUBLISH_BRANCH',
                         'publish_branch больше не поддерживается','penpot_owner_handoff.py seal',
                         'Journal-beta27-Penpot-verified','Journal-beta27-Penpot-owner-handoff'):
            self.assertIn(expected,workflow)
        for forbidden in ('contents: write','git push','git -c user.name','gh auth setup-git','git lfs push'):
            self.assertNotIn(forbidden,workflow)

    def test_actions_cannot_publish(self):
        with patch.dict(os.environ,{'GITHUB_ACTIONS':'true'}),self.assertRaisesRegex(ValueError,'Actions cannot'):
            handoff.owner_publish(1,Path('atlas'),Path('proof'),Path('.'))


if __name__=='__main__':unittest.main()
