"""Supervisor-only fixtures: these temp files are never counted as native UI output."""
import importlib.util
from itertools import product
import json
import os
import shutil
import subprocess
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch
from uuid import uuid4

ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location('apple_job',ROOT/'scripts/acceptance/apple_job.py')
job=importlib.util.module_from_spec(spec);spec.loader.exec_module(job)

class AppleProbeProgress(unittest.TestCase):
    def test_only_current_ipad_process_can_supply_the_directory(self):
        with tempfile.TemporaryDirectory() as tmp:
            device, session = str(uuid4()).upper(), str(uuid4())
            data = Path(tmp).resolve()/device/'data'
            apps = data/'Containers/Data/Application'
            docs = apps/str(uuid4())/'Documents'
            docs.mkdir(parents=True)
            inventory = {'devices':{'com.apple.CoreSimulator.SimRuntime.iOS-27-0':[
                dict(udid=device, name='iPad (A16)', isAvailable=True, dataPath=str(data))]}}
            def resolve(result='org.journalqa.widgets.v2: 321'):
                return job.session_container(inventory, device, session, result, deadline=0)
            (docs/('journal-'+str(uuid4()))).write_text('321')
            with self.assertRaises(TimeoutError):
                resolve()
            marker = docs/('journal-'+session)
            marker.write_text('321')
            self.assertEqual(resolve(), docs.parent)
            for invalid in ('org.journalqa.widgets.v2: 322','other: 321',''):
                with self.assertRaises(ValueError):
                    resolve(invalid)
            second = apps/str(uuid4())/'Documents'
            second.mkdir(parents=True)
            (second/marker.name).write_text('321')
            with self.assertRaises(ValueError):
                resolve()
            marker.unlink()
            (second/marker.name).unlink()
            marker.symlink_to(__file__)
            with self.assertRaises(ValueError):
                resolve()
            with self.assertRaises(ValueError):
                job.session_container(inventory, str(uuid4()), session, 'org.journalqa.widgets.v2: 321', 0)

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

    def test_denied_or_slow_cleanup_never_blocks_the_diagnostic_path(self):
        for denied in (False, True):
            with self.subTest(denied=denied):
                process = Mock(pid=246, name='isolated command')
                process.wait.side_effect = subprocess.TimeoutExpired('xcrun', 1)
                process.poll.return_value = None
                with patch.object(job.subprocess, 'Popen', return_value=process) as launch, \
                        patch.object(job.os, 'killpg') as send:
                    if denied:
                        send.side_effect = [None, PermissionError('denied')]
                    self.assertEqual(job.bounded(1, ['xcrun','simctl']), 124)
                self.assertTrue(launch.call_args.kwargs['start_new_session'])
                for channel in ('stdout','stderr'):
                    self.assertTrue(launch.call_args.kwargs[channel].closed)
                self.assertEqual([c.args for c in send.call_args_list],
                                 [(246, job.signal.SIGTERM), (246, job.signal.SIGKILL)])
                budgets = [c.kwargs['timeout'] for c in process.wait.call_args_list]
                self.assertEqual(budgets, [1,4] if denied else [1,4,1])

    def test_boot_uses_selected_device_metadata_without_extra_simctl_queries(self):
        for fail_install, ui in product((False,True), ('disabled','missing','selector-failed','open-failed','opened')):
            with self.subTest(fail_install=fail_install, ui=ui), tempfile.TemporaryDirectory() as td:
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
                developer = root/'Xcode 27.app/Contents/Developer'
                app = developer/'Applications/Simulator.app'
                if ui in ('opened', 'open-failed'):
                    app.mkdir(parents=True)
                (bin_dir/'xcode-select').write_text(
                    '#!/usr/bin/env python3\n'
                    'from pathlib import Path\n'
                    'import sys\n'
                    "Path('selector-called').write_text('yes')\n"
                    f'print({str(developer)!r});sys.exit({7 if ui == "selector-failed" else 0})\n')
                (bin_dir/'open').write_text(
                    '#!/usr/bin/env python3\n'
                    'import json,sys\n'
                    'from pathlib import Path\n'
                    "Path('open-called').write_text(json.dumps(sys.argv[1:]))\n"
                    f'sys.exit(0 if Path(sys.argv[2]).is_dir() and {ui == "opened"!r} else 1)\n')
                for name in ('git','xcrun','xcode-select','open'):(bin_dir/name).chmod(0o755)
                # The unit stub never opens a simulator. It rejects every extra
                # query so the proven optional metadata timeout cannot recur.
                diag=root/'diagnostics/iPhone';diag.mkdir(parents=True)
                (diag/'build.txt').write_text('SDK: 27.1\nDevice: iPhone\nSHA: unit-source\n')
                env={**os.environ,'PATH':str(bin_dir)+os.pathsep+os.environ['PATH'],'RUNNER_TEMP':str(root/'runner'),
                     'GITHUB_ACTIONS':'true','RUNNER_ENVIRONMENT':'github-hosted',
                     'JOURNAL_WIDGET_SIMULATOR_UI':'0' if ui=='disabled' else '1'}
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
                self.assertEqual((root/'selector-called').exists(), ui != 'disabled')
                self.assertEqual((root/'open-called').exists(), ui in ('opened','open-failed'))
                if ui in ('opened', 'open-failed'):
                    self.assertEqual(json.loads((root/'open-called').read_text()),
                                     ['-a',str(app),'--args','-CurrentDeviceUDID',udid])
                if ui == 'opened':
                    self.assertIn('Simulator UI requested', metadata)
                elif ui != 'disabled':
                    self.assertIn('Simulator UI unavailable', metadata)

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
                'if a[0]=="bounded":\n'
                "    with (Path.cwd()/'deadlines.jsonl').open('a') as f:f.write(json.dumps(a)+chr(10))\n"
                '    sys.exit(subprocess.run(a[2:]).returncode)\n'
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
            limits=[json.loads(line) for line in (root/'deadlines.jsonl').read_text().splitlines()]
            self.assertEqual(limits,[['bounded','40','xcrun',*commands[0]],
                                     ['bounded','210','xcrun',*commands[1]]])
            calls=[json.loads(line) for line in (root/'watcher.jsonl').read_text().splitlines()]
            self.assertEqual([x[0] for x in calls],['watch','preview','watch'])
            self.assertEqual([calls[0][-2:],calls[2][-2:]],[['150','70'],['615','100']])
            self.assertEqual([calls[0][1],calls[2][1]],[str(data/'Documents/showcase'),str(data/'Documents/full')])
            self.assertEqual([calls[0][2],calls[2][2]],[str(root/'quick/iPad'),str(root/'evidence/iPad')])
            # Existing phase files must not be interpreted as a fresh capture.
            (data/'Documents/showcase').mkdir(parents=True)
            stale=subprocess.run(['bash',str(ROOT/'scripts/acceptance/apple.sh'),'showcase','iPad'],cwd=root,env=env,capture_output=True,text=True,timeout=12)
            self.assertNotEqual(stale.returncode,0)
            self.assertIn('Stale native probe phase directory',stale.stdout+stale.stderr)
            commands=[json.loads(line) for line in (root/'commands.jsonl').read_text().splitlines()]
            self.assertEqual(sum(a[:2]==['simctl','launch'] for a in commands),1)


    def test_rejected_cases_are_collected_until_terminal_failure(self):
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as td:
            a,b=Path(td)/'sim',Path(td)/'out';a.mkdir()
            failed=a/'failed-cases';failed.mkdir()
            (failed/'first.png').write_bytes(b'actual-image-transfer-unit')
            (failed/'first.json').write_text(json.dumps({'id':'first','errors':['metricValue overflow'],'png':'first.png'}))
            (a/'progress.txt').write_text('1/3 first · rejected: 0')
            ticks=[]
            def continue_producer(_):
                ticks.append(1)
                # A nonterminal rejection must not stop the watcher before
                # later cases have actually been attempted.
                self.assertTrue((b/'failed-cases/first.json').exists())
                self.assertFalse((b/'done.txt').exists())
                if len(ticks)==1:
                    (a/'middle.png').write_bytes(b'accepted-image-transfer-unit')
                    (a/'rows.json').write_text(json.dumps([{'id':'middle','png':'middle.png'}]))
                    (a/'progress.txt').write_text('2/3 middle · rejected: 1')
                else:
                    self.assertTrue((b/'middle.png').exists())
                    (failed/'last.json').write_text(json.dumps({'id':'last','errors':['wrong semantic copy','render unavailable']}))
                    (a/'progress.txt').write_text('3/3 last · rejected: 1')
                    (a/'failed.txt').write_text('native matrix rejected 2/3 cases')
            with patch.object(job.time,'sleep',continue_producer):
                with self.assertRaisesRegex(SystemExit,'rejected 2/3'):
                    job.sync_progress(a,b,1,1)
            self.assertEqual(len(ticks),2)
            self.assertEqual(sorted(x.name for x in (b/'failed-cases').iterdir()),['first.json','first.png','last.json'])
            self.assertEqual(json.loads((b/'failed-cases/last.json').read_text())['errors'],['wrong semantic copy','render unavailable'])
            self.assertEqual(json.loads((b/'rows.json').read_text()),[{'id':'middle','png':'middle.png'}])
            self.assertFalse((b/'first.png').exists())
            self.assertFalse((b/'done.txt').exists())
            self.assertFalse((b/'manifest.json').exists())

    def test_terminal_failure_syncs_late_rejected_and_accepted_images(self):
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as td:
            a,b=Path(td)/'sim',Path(td)/'out';a.mkdir()
            failed=a/'failed-cases';failed.mkdir()
            (failed/'first.png').write_bytes(b'first-image-unit')
            (failed/'first.json').write_text('{"id":"first"}')
            original=shutil.copyfile
            finished=[]
            def finish_during_copy(src,dst):
                original(src,dst)
                if Path(src)==failed/'first.png' and not finished:
                    finished.append(True)
                    (a/'late-good.png').write_bytes(b'late-success-unit')
                    (a/'rows.json').write_text(json.dumps([{'id':'late-good','png':'late-good.png'}]))
                    (failed/'late-bad.png').write_bytes(b'late-rejected-unit')
                    (failed/'late-bad.json').write_text('{"id":"late-bad","errors":["last placement overflow"]}')
                    (a/'failed.txt').write_text('native matrix rejected 2/3 cases')
            with patch.object(job.shutil,'copyfile',finish_during_copy):
                with self.assertRaisesRegex(SystemExit,'rejected 2/3'):
                    job.sync_progress(a,b,1,1)
            self.assertEqual((b/'late-good.png').read_bytes(),b'late-success-unit')
            self.assertEqual((b/'failed-cases/late-bad.png').read_bytes(),b'late-rejected-unit')
            self.assertEqual(json.loads((b/'failed-cases/late-bad.json').read_text())['errors'],['last placement overflow'])
            self.assertFalse((b/'done.txt').exists())

    def test_success_marker_with_any_rejected_case_is_never_copied(self):
        with tempfile.TemporaryDirectory() as td:
            a,b=Path(td)/'sim',Path(td)/'out';a.mkdir()
            (a/'failed-cases').mkdir()
            (a/'failed-cases/bad.json').write_text('{"id":"bad","errors":["bad primary"]}')
            (a/'done.txt').write_text('ok')
            (a/'rows.json').write_text('[]')
            with self.assertRaisesRegex(SystemExit,'contains rejected cases'):
                job.sync_progress(a,b,1,1)
            self.assertEqual((b/'failed-cases/bad.json').read_bytes(),(a/'failed-cases/bad.json').read_bytes())
            self.assertFalse((b/'done.txt').exists())

    def test_partial_proof_cannot_make_showcase_or_full_manifest(self):
        import sys
        sys.path.insert(0,str(ROOT/'scripts/acceptance'))
        from verify import require_completed_apple_phase,verify
        with tempfile.TemporaryDirectory() as td:
            folder=Path(td)/'iPad';folder.mkdir()
            with self.assertRaisesRegex(ValueError,'no successful completion'):
                require_completed_apple_phase(folder)
            (folder/'done.txt').write_text('wrong-marker')
            with self.assertRaisesRegex(ValueError,'no successful completion'):
                require_completed_apple_phase(folder)
            (folder/'done.txt').write_text('ok')
            require_completed_apple_phase(folder)
            for name in ('failed-cases','failed.txt'):
                item=folder/name
                if name=='failed-cases':
                    item.mkdir();(item/'reject.json').write_text('{"id":"reject"}')
                else:item.write_text('failure')
                # Even a contradictory "ok" marker cannot override failure.
                for validator in (require_completed_apple_phase,lambda f:verify(f,'unit'),lambda f:job.preview(f,'unit')):
                    with self.assertRaisesRegex(ValueError,'contains rejected cases'):
                        validator(folder)
                self.assertFalse((folder/'manifest.json').exists())
                if item.is_dir():shutil.rmtree(item)
                else:item.unlink()


if __name__=='__main__':unittest.main()
