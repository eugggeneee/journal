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

    def test_completion_receipt_copies_png_written_after_initial_glob(self):
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as td:
            a,b=Path(td)/'sim',Path(td)/'out';a.mkdir()
            (a/'first.png').write_bytes(b'first-unit-image')
            (a/'rows.json').write_text(json.dumps([{'png':'first.png'}]))
            original_glob=Path.glob;original_copy=shutil.copyfile
            def snapshot_glob(path,pattern):
                if path==a and pattern=='*.png':return iter([a/'first.png'])
                return original_glob(path,pattern)
            def producer_finishes_during_copy(src,dst):
                original_copy(src,dst)
                if Path(src)==a/'first.png':
                    (a/'last.png').write_bytes(b'last-unit-image')
                    (a/'rows.json').write_text(json.dumps([{'png':'first.png'},{'png':'last.png'}]))
                    (a/'done.txt').write_text('ok')
            with patch.object(Path,'glob',snapshot_glob),patch.object(job.shutil,'copyfile',producer_finishes_during_copy):
                job.sync_progress(a,b,1,1)
            self.assertEqual((b/'last.png').read_bytes(),b'last-unit-image')
            self.assertEqual(len(json.loads((b/'rows.json').read_text())),2)
            self.assertEqual((b/'done.txt').read_text(),'ok')

    def test_completion_claiming_missing_png_is_not_marked_done(self):
        with tempfile.TemporaryDirectory() as td:
            a,b=Path(td)/'sim',Path(td)/'out';a.mkdir()
            (a/'rows.json').write_text(json.dumps([{'png':'missing.png'}]))
            (a/'done.txt').write_text('ok')
            with self.assertRaisesRegex(SystemExit,'missing/invalid PNG'):
                job.sync_progress(a,b,1,1)
            self.assertFalse((b/'done.txt').exists())

    def test_showcase_then_full_uses_one_native_launch_and_same_container(self):
        with tempfile.TemporaryDirectory() as td:
            root=Path(td);bin_dir=root/'bin';bin_dir.mkdir()
            scripts=root/'scripts/acceptance';scripts.mkdir(parents=True)
            data=root/'unit app container'
            (bin_dir/'git').write_text('#!/bin/sh\necho unit-source\n')
            (bin_dir/'xcrun').write_text(
                '#!/usr/bin/env python3\n'
                'import json,sys\n'
                'from pathlib import Path\n'
                'a=sys.argv[1:]\n'
                "with (Path.cwd()/'commands.jsonl').open('a') as f:f.write(json.dumps(a)+chr(10))\n"
                f'if a==["simctl","get_app_container","device-unit","org.journalqa.widgets.v2","data"]:print({str(data)!r});sys.exit(0)\n'
                'if a==["simctl","launch","device-unit","org.journalqa.widgets.v2","--journal-proof=combined"]:sys.exit(0)\n'
                'sys.exit(96)\n'
            )
            for name in ('git','xcrun'):(bin_dir/name).chmod(0o755)
            # Stub watcher only for the command-orchestration test. Real file
            # transfer, completion receipt and failure rules are tested above.
            (scripts/'apple_job.py').write_text(
                'import json,subprocess,sys\nfrom pathlib import Path\n'
                'a=sys.argv[1:]\n'
                'if a[0]=="bounded":sys.exit(subprocess.run(a[2:]).returncode)\n'
                "with (Path.cwd()/'watcher.jsonl').open('a') as f:f.write(json.dumps(a)+chr(10))\n"
            )
            diag=root/'diagnostics/iPad';diag.mkdir(parents=True)
            (diag/'device.txt').write_text('actuality not claimed in unit test')
            tmp=root/'runner/journal-apple-iPad';tmp.mkdir(parents=True)
            (tmp/'udid').write_text('device-unit')
            env={**os.environ,'PATH':str(bin_dir)+os.pathsep+os.environ['PATH'],'RUNNER_TEMP':str(root/'runner')}
            for phase in ('showcase','full'):
                r=subprocess.run(['bash',str(ROOT/'scripts/acceptance/apple.sh'),phase,'iPad'],cwd=root,env=env,capture_output=True,text=True,timeout=12)
                self.assertEqual(r.returncode,0,r.stdout+r.stderr)
            commands=[json.loads(line) for line in (root/'commands.jsonl').read_text().splitlines()]
            self.assertEqual([x[:2] for x in commands],[['simctl','get_app_container'],['simctl','launch']])
            self.assertEqual(commands[-1][-1],'--journal-proof=combined')
            calls=[json.loads(line) for line in (root/'watcher.jsonl').read_text().splitlines()]
            self.assertEqual([x[0] for x in calls],['watch','preview','watch'])
            self.assertEqual([calls[0][1],calls[2][1]],[str(data/'Documents/showcase'),str(data/'Documents/full')])
            self.assertEqual([calls[0][2],calls[2][2]],[str(root/'quick/iPad'),str(root/'evidence/iPad')])
            # Existing phase files must not be interpreted as a fresh capture.
            (data/'Documents/showcase').mkdir(parents=True)
            stale=subprocess.run(['bash',str(ROOT/'scripts/acceptance/apple.sh'),'showcase','iPad'],cwd=root,env=env,capture_output=True,text=True,timeout=12)
            self.assertNotEqual(stale.returncode,0)
            self.assertIn('Stale native probe phase directory',stale.stdout+stale.stderr)
            commands=[json.loads(line) for line in (root/'commands.jsonl').read_text().splitlines()]
            self.assertEqual(sum(a[:2]==['simctl','launch'] for a in commands),1)



if __name__=='__main__':unittest.main()
