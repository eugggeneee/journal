"""SwiftPM recovery gates; local synthetic Git repositories and fake runners only."""
from copy import deepcopy
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch, Mock

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/screenshots'))
import app_ios_spm_guard as g


def lock(revisions=None):
    revisions = revisions or {n:str(i+1)*40 for i,n in enumerate(g.REMOTES)}
    return dict(version=3,pins=[dict(identity=n,kind='remoteSourceControl',location=url,
                state=dict(revision=revisions[n],**({'branch':g.BRANCHES[n]} if n in g.BRANCHES else {'version':'.'.join(map(str,g.VERSION_MIN[n]))})))
                for n,url in g.REMOTES.items()])


def raw(value=None):
    return json.dumps(value or lock(),sort_keys=True).encode()


class LockTest(unittest.TestCase):
    def test_exact_inventory_origins_and_branch(self):
        value=lock()
        pins=g.parse_lock(raw(value))
        self.assertEqual(set(pins),set(g.REMOTES))
        self.assertEqual(pins['dkimagepickercontroller']['branch'],'4.3.9')
        self.assertEqual(g.canonical_remote('https://github.com/kirualex/SwiftyGif.git'),g.REMOTES['swiftygif'])
        for mutate in (
            lambda v:v['pins'].pop(),
            lambda v:v['pins'].append(deepcopy(v['pins'][0])),
            lambda v:v['pins'][0].__setitem__('location','https://github.com/other/DKImagePickerController'),
            lambda v:v['pins'][0]['state'].__setitem__('branch','master'),
            lambda v:v['pins'][0]['state'].__setitem__('revision','short'),
            lambda v:v['pins'][0]['state'].__setitem__('version','4.3.9'),
            lambda v:v['pins'][0].__setitem__('kind','localSourceControl'),
            lambda v:v.__setitem__('version',1),
        ):
            changed=deepcopy(value);mutate(changed)
            with self.assertRaises(ValueError):g.parse_lock(raw(changed))
        with self.assertRaises(ValueError):g.parse_lock(b'{"version":3,"version":3,"pins":[]}')
        for url in ('http://github.com/a/b','https://user:pass@github.com/a/b','https://github.com/a/b?secret=1','https://example.com/a/b'):
            with self.assertRaises(ValueError):g.canonical_remote(url)

    def test_pin_state_preserves_preexisting_bytes_and_detects_conflicts(self):
        with tempfile.TemporaryDirectory() as tmp:
            app=Path(tmp);state=g.PinState()
            self.assertIsNone(state.observe(app));self.assertIsNone(state.raw)
            a=app/g.LOCK_PATHS[0];a.parent.mkdir(parents=True)
            a.write_bytes(raw())
            state.observe(app);self.assertEqual(state.raw,a.read_bytes())
            with patch.object(g,'verify_checkouts',return_value={n:dict(revision=p['revision'],origin=p['origin']) for n,p in g.parse_lock(raw()).items()}),patch.object(g,'plugin_manifest',return_value=g.FILE_PICKER_SHA):
                self.assertEqual(g.validate_receipt(state.observe(app,complete=True)),raw())
            b=app/g.LOCK_PATHS[1];b.parent.mkdir(parents=True);b.write_bytes(raw()+b'\n')
            with self.assertRaisesRegex(ValueError,'Conflicting'):state.observe(app)
            b.write_bytes(raw());state.observe(app)
            a.write_bytes(raw()+b'\n');b.write_bytes(raw()+b'\n')
            with self.assertRaisesRegex(ValueError,'changed'):state.observe(app)
            a.unlink();b.unlink()
            with self.assertRaisesRegex(ValueError,'removed'):state.observe(app)

    def test_real_checkout_head_origin_and_clean_tree(self):
        with tempfile.TemporaryDirectory() as tmp:
            app=Path(tmp)
            checkouts=app/'build/ios/SourcePackages/checkouts';checkouts.mkdir(parents=True)
            mirrors=checkouts.parent/'repositories';mirrors.mkdir()
            revisions={}
            def git(p,*a):
                return subprocess.check_output(['git','-C',str(p),*a],stderr=subprocess.DEVNULL,text=True).strip()
            for i,(name,url) in enumerate(g.REMOTES.items()):
                repo=app/f'source-{name}';repo.mkdir();git(repo,'init','-q')
                (repo/'file').write_text(name);git(repo,'add','file')
                git(repo,'-c','user.name=Test','-c','user.email=test@example.invalid','commit','-qm','fixture')
                revisions[name]=git(repo,'rev-parse','HEAD')
                checkout=checkouts/name
                if i==0:
                    mirror=mirrors/(name+'-hash')
                    git(repo,'clone','--bare',str(repo),str(mirror))
                    git(mirror,'remote','set-url','origin',url)
                    git(repo,'clone',str(mirror),str(checkout))
                else:
                    git(repo,'clone',str(repo),str(checkout))
                    git(checkout,'remote','set-url','origin',url)
            pins=g.parse_lock(raw(lock(revisions)))
            self.assertEqual(g.verify_checkouts(app,pins),{n:dict(revision=r,origin=g.REMOTES[n]) for n,r in revisions.items()})
            path=checkouts/'swiftygif'
            (path/'file').write_text('changed')
            with self.assertRaisesRegex(ValueError,'clean tree'):g.verify_checkouts(app,pins)
            git(path,'checkout','--','file');git(path,'remote','set-url','origin','https://github.com/other/swiftygif')
            with self.assertRaisesRegex(ValueError,'origin'):g.verify_checkouts(app,pins)


class ResolveTest(unittest.TestCase):
    def setUp(self):
        self.command=['xcrun','xcodebuild','-clonedSourcePackagesDirPath','/some/SourcePackages','-resolvePackageDependencies']
        self.state=SimpleNamespace(retry_used=False,observe=Mock())
        self.active=False
        self.left=3600
        self.sup=SimpleNamespace(run_native_command=Mock())

    def call(self):
        g.bounded_resolve(self.sup,self.command,Path('/app/ios'),Path('/logs/prewarm.log'),
                          lambda:self.left,lambda:not self.active,self.state,Path('/app'))

    def test_one_exact_timeout_retry_and_frozen_cache(self):
        self.sup.run_native_command.side_effect=[subprocess.TimeoutExpired(self.command,g.FIRST_TIMEOUT),'ok']
        self.call()
        self.assertTrue(self.state.retry_used)
        first,second=self.sup.run_native_command.call_args_list
        self.assertEqual(first.args[0:2],second.args[0:2])
        self.assertEqual(first.args[3],g.FIRST_TIMEOUT);self.assertEqual(second.args[3],g.RETRY_TIMEOUT)
        self.assertEqual(second.args[2].name,'prewarm-retry.log')
        self.assertEqual(self.state.observe.call_count,3)
        self.assertTrue(self.state.observe.call_args.kwargs['complete'])
        self.sup.run_native_command.reset_mock(side_effect=True)
        self.sup.run_native_command.side_effect=subprocess.TimeoutExpired(self.command,g.FIRST_TIMEOUT)
        with self.assertRaises(subprocess.TimeoutExpired):self.call()
        self.assertEqual(self.sup.run_native_command.call_count,1)  # one retry per whole shard

    def test_no_retry_after_callback_wrong_failure_or_insufficient_budget(self):
        for error in (subprocess.CalledProcessError(1,self.command),
                      subprocess.TimeoutExpired(['flutter','test'],g.FIRST_TIMEOUT)):
            self.sup.run_native_command.reset_mock(side_effect=True)
            self.sup.run_native_command.side_effect=error
            with self.assertRaises(type(error)):self.call()
            self.assertEqual(self.sup.run_native_command.call_count,1)
            self.assertFalse(self.state.retry_used)
        def late(*_):
            self.active=True
            raise subprocess.TimeoutExpired(self.command,g.FIRST_TIMEOUT)
        self.sup.run_native_command.reset_mock(side_effect=True);self.sup.run_native_command.side_effect=late
        with self.assertRaises(subprocess.TimeoutExpired):self.call()
        self.assertEqual(self.sup.run_native_command.call_count,1)
        self.assertFalse(self.state.retry_used)
        self.active=False;self.left=g.CAPTURE_RESERVE+120
        self.sup.run_native_command.reset_mock(side_effect=True)
        self.sup.run_native_command.side_effect=subprocess.TimeoutExpired(self.command,120)
        with self.assertRaises(subprocess.TimeoutExpired):self.call()
        self.assertEqual(self.sup.run_native_command.call_count,1)
        self.assertFalse(self.state.retry_used)

    def test_second_timeout_is_terminal(self):
        self.sup.run_native_command.side_effect=subprocess.TimeoutExpired(self.command,g.FIRST_TIMEOUT)
        with self.assertRaises(subprocess.TimeoutExpired):self.call()
        self.assertEqual(self.sup.run_native_command.call_count,2)


class GuardTest(unittest.TestCase):
    def test_original_app_error_not_retried_and_original_hooks_restored(self):
        app=Path('/app');log=Path('/logs/phase.log');now=[0.0];clock=lambda:now[0]
        state=SimpleNamespace(retry_used=False,observe=Mock())
        resolve=['xcrun','xcodebuild','-resolvePackageDependencies']
        settings=['xcrun','xcodebuild','-showBuildSettings']
        sup=SimpleNamespace(reviewed_sdk=Mock(return_value=True),project_ready=Mock(return_value=True),
             xcode_commands=Mock(return_value=((resolve,app),(settings,app))),
             run_native_command=Mock(return_value='settings'),verified_settings=Mock(),NATIVE_STEP_TIMEOUT=300,
             prewarm=Mock())
        oldwarm=sup.prewarm
        actual=Mock(side_effect=subprocess.CalledProcessError(1,['flutter','test']))
        def original(*a,**kw):
            self.assertEqual(kw['total_timeout'],3600)
            sup.prewarm(app,'uuid',log,lambda:3000)
            actual()
        rec=SimpleNamespace(guarded_capture=original)
        with patch.object(g.platform,'system',return_value='Darwin'),patch.object(g,'plugin_manifest',return_value=g.FILE_PICKER_SHA):
            with g.install_guard(rec,sup,state,'weekday',7800,clock=clock):
                with self.assertRaises(subprocess.CalledProcessError):
                    rec.guarded_capture(['flutter','test'],app,log,'uuid',pristine=lambda:True)
                self.assertIs(sup.prewarm,oldwarm)
            self.assertIs(rec.guarded_capture,original)
        self.assertEqual(actual.call_count,1)
        self.assertEqual(sup.run_native_command.call_count,2)
        self.assertEqual(sup.run_native_command.call_args_list[1].args[0],settings)
        sup.verified_settings.assert_called_once_with('settings')

    def test_global_wall_clock_budget_before_native_test(self):
        now=[0.0];clock=lambda:now[0]
        sup=SimpleNamespace(reviewed_sdk=Mock(return_value=True),project_ready=Mock(return_value=True))
        state=SimpleNamespace(observe=Mock())
        original=Mock();rec=SimpleNamespace(guarded_capture=original)
        with patch.object(g.platform,'system',return_value='Darwin'),patch.object(g,'plugin_manifest',return_value=g.FILE_PICKER_SHA):
            with g.install_guard(rec,sup,state,'sunday',1000,clock=clock):
                now[0]=900
                with self.assertRaisesRegex(ValueError,'budget exhausted'):
                    rec.guarded_capture(['flutter','test'],Path('/app'),Path('/log'),'uuid',pristine=lambda:True)
        original.assert_not_called()


if __name__=='__main__':unittest.main()
