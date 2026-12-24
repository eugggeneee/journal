"""Supervisor-only fixtures: these temp files are never counted as native UI output."""
import importlib.util
import json
import os
import shutil
import subprocess
from pathlib import Path
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location('apple_job',ROOT/'scripts/acceptance/apple_job.py')
job=importlib.util.module_from_spec(spec);spec.loader.exec_module(job)

class AppleProbeProgress(unittest.TestCase):
    def test_partial_survives_failure_and_no_pass_is_fabricated(self):
        with tempfile.TemporaryDirectory() as td:
            a,b=Path(td)/'sim',Path(td)/'out';a.mkdir()
            (a/'case.png').write_bytes(b'atomic-file-copy-unit-test')
            (a/'failed.txt').write_text('deliberate test failure')
            (a/'rows.json').write_text(json.dumps([{'id':'case'}]))
            with self.assertRaisesRegex(SystemExit,'deliberate test failure'):
                job.sync_progress(a,b,1,1)
            self.assertEqual((b/'case.png').read_bytes(),(a/'case.png').read_bytes())
            self.assertFalse((b/'done.txt').exists())
            self.assertFalse((b/'manifest.json').exists())
    def test_finished_report_copied(self):
        with tempfile.TemporaryDirectory() as td:
            a,b=Path(td)/'sim',Path(td)/'out';a.mkdir()
            (a/'done.txt').write_text('ok');(a/'rows.json').write_text('[]')
            job.sync_progress(a,b,1,1)
            self.assertEqual((b/'done.txt').read_text(),'ok')
    def test_deadline_is_enforced(self):
        import sys
        self.assertEqual(job.bounded(2,[sys.executable,'-c','pass']),0)
        self.assertEqual(job.bounded(1,[sys.executable,'-c','import time;time.sleep(20)']),124)

    def test_boot_uses_selected_device_metadata_without_extra_simctl_queries(self):
        for fail_install in (False,True):
            with self.subTest(fail_install=fail_install), tempfile.TemporaryDirectory() as td:
                root=Path(td);bin_dir=root/'bin';bin_dir.mkdir()
                scripts=root/'scripts/acceptance';scripts.mkdir(parents=True)
                shutil.copyfile(ROOT/'scripts/acceptance/apple_job.py',scripts/'apple_job.py')
                runtime='com.apple.CoreSimulator.SimRuntime.iOS-27-0';udid='unit-27-selected'
                fixture={'devices':{
                    'com.apple.CoreSimulator.SimRuntime.iOS-26-5':[
                        {'isAvailable':True,'name':'iPhone 17','state':'Booted','udid':'old-runtime'}],
                    runtime:[
                        {'isAvailable':True,'name':'iPhone 18 Pro','state':'Booted','udid':udid},
                        {'isAvailable':True,'name':'iPad Pro','state':'Shutdown','udid':'tablet'}]}}
                (bin_dir/'git').write_text('#!/bin/sh\necho unit-source\n')
                (bin_dir/'xcrun').write_text(
                    '#!/usr/bin/env python3\n'
                    'import json,os,sys\n'
                    'from pathlib import Path\n'
                    'a=sys.argv[1:]\n'
                    "p=Path.cwd()/'commands.jsonl'\n"
                    'with p.open("a") as out:out.write(json.dumps(a)+chr(10))\n'
                    'if a==["simctl","list","devices","available","-j"]:\n'
                    f'    print({json.dumps(json.dumps(fixture))});sys.exit(0)\n'
                    f'if a[:2] in (["simctl","boot"],["simctl","bootstatus"]) and a[2]=={udid!r}:sys.exit(0)\n'
                    f'if a[:2]==["simctl","install"] and a[2]=={udid!r}:sys.exit({7 if fail_install else 0})\n'
                    'sys.exit(96)\n'
                )
                for name in ('git','xcrun'):(bin_dir/name).chmod(0o755)
                # The unit stub never opens a simulator. It rejects every extra
                # query so the proven optional metadata timeout cannot recur.
                diag=root/'diagnostics/iPhone';diag.mkdir(parents=True)
                (diag/'build.txt').write_text('SDK: 27.1\nDevice: iPhone\nSHA: unit-source\n')
                env={**os.environ,'PATH':str(bin_dir)+os.pathsep+os.environ['PATH'],'RUNNER_TEMP':str(root/'runner')}
                result=subprocess.run(['bash',str(ROOT/'scripts/acceptance/apple.sh'),'boot','iPhone'],cwd=root,env=env,
                    capture_output=True,text=True,timeout=12)
                self.assertEqual(result.returncode,7 if fail_install else 0,result.stdout+result.stderr)
                commands=[json.loads(line) for line in (root/'commands.jsonl').read_text().splitlines()]
                self.assertEqual([x[:2] for x in commands],
                    [['simctl','list'],['simctl','boot'],['simctl','bootstatus'],['simctl','install']])
                self.assertEqual(commands[1][2],udid);self.assertEqual(commands[2][2],udid);self.assertEqual(commands[3][2],udid)
                metadata=(diag/'device.txt').read_text()
                for fact in ('SDK: 27.1','Selected simulator: iPhone 18 Pro',f'UDID: {udid}',runtime):
                    self.assertIn(fact,metadata)
                self.assertEqual('Probe installation: success' in metadata,not fail_install)

if __name__=='__main__':unittest.main()
