"""Offline publication faults + dry-run entry point. No GitHub writes or signing secrets."""
import contextlib
import copy
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
import zipfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/release'))
import installer_identity as identity
import proof_receipts as receipts
import publish_verified as release

if __package__:
    from .ipa_signature_fixture import GROUP, GROUP_KEY, signed_binary
else:
    from ipa_signature_fixture import GROUP, GROUP_KEY, signed_binary

SHA = 'a' * 40
OTHER = 'b' * 40
TAG = 'v1.1.1-beta.22'
REPO = 'eugggeneee/journal'


class Store:
    def __init__(self):
        self.ref = self.item = None
        self.writes = []
        self.after_upload = lambda: None
        self.after_publish = lambda: None

    def get(self, tag):
        return copy.deepcopy(self.item)

    def state(self, _id):
        return copy.deepcopy(self.item)

    def tag(self, _tag):
        return self.ref

    def create_ref(self, tag, sha):
        if self.ref is not None:
            raise release.PolicyError('ref exists')
        self.writes.append('ref')
        self.ref = sha

    def draft(self, tag, sha, notes):
        self.writes.append('draft')
        self.item = dict(tag_name=tag, target_commitish=sha, body=notes, draft=True,
                         prerelease='-' in tag, assets=[], id=7)
        return copy.deepcopy(self.item)

    def upload(self, release_id, a):
        assert release_id == 7
        self.writes.append('upload')
        self.item['assets'].append(dict(name=a.path.name, size=a.size, digest=a.digest, state='uploaded'))
        self.after_upload()

    def publish(self, release_id, prerelease):
        assert self.item['id'] == release_id
        assert self.item['prerelease'] == prerelease
        self.writes.append('publish')
        self.item['draft'] = False
        self.after_publish()


class Publication(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.cloud = Store()

    def files(self, tag):
        for suffix in ('android.apk', 'ios.ipa'):
            (self.root / f'Journal-{tag}-{suffix}').write_bytes(suffix.encode())
        return release.inventory(tag, self.root)

    def run_release(self, tag=TAG, create=True, run='100'):
        return release.execute(self.cloud, tag, SHA, create, run, self.files(tag), 'Release notes')

    def test_only_two_verified_installers_stable_beta_rc_and_revision(self):
        for tag in [TAG, 'v1.1.1-rc.2', 'v1.1.1', 'v1.1.1.a1']:
            with self.subTest(tag=tag):
                self.cloud = Store()
                self.assertEqual(self.run_release(tag), 'published')
                self.assertEqual(self.cloud.ref, SHA)
                self.assertEqual(self.cloud.writes, ['draft', 'upload', 'upload', 'ref', 'publish'])
                self.assertEqual({a['name'] for a in self.cloud.item['assets']}, self.files(tag).keys())
                self.assertEqual(self.cloud.item['prerelease'], '-' in tag)

    def test_preexisting_tag_missing_changed_or_present_when_creating(self):
        for create, ref in [(False, None), (False, OTHER), (True, SHA), (True, OTHER)]:
            self.cloud = Store()
            self.cloud.ref = ref
            with self.subTest(create=create, ref=ref), self.assertRaises(release.PolicyError):
                self.run_release(create=create)
            self.assertEqual(self.cloud.writes, [])
        self.cloud.ref = SHA
        self.run_release(create=False)
        self.assertNotIn('ref', self.cloud.writes)

    def test_verified_public_noop_no_write(self):
        self.run_release()
        self.cloud.writes = []
        self.assertEqual(self.run_release(create=False), 'recovered')
        self.assertEqual(self.run_release(create=False,run='201'), 'existing')
        self.assertEqual(self.cloud.writes, [])

    def test_partial_draft_recovers_without_reupload_or_overwrite(self):
        def interrupt():
            raise OSError('upload reply lost')
        self.cloud.after_upload = interrupt
        with self.assertRaises(OSError):
            self.run_release()
        self.assertTrue(self.cloud.item['draft'])
        self.assertIsNone(self.cloud.ref)
        self.cloud.after_upload = lambda: None
        self.cloud.writes = []
        self.assertEqual(self.run_release(), 'published')
        self.assertEqual(self.cloud.writes, ['upload', 'ref', 'publish'])

    def test_foreign_draft_or_mismatched_target_not_appropriated(self):
        def interrupt():
            raise OSError
        self.cloud.after_upload = interrupt
        with self.assertRaises(OSError):
            self.run_release()
        self.cloud.writes.clear()
        for change in [('body', 'old'), ('target_commitish', OTHER)]:
            old = self.cloud.item[change[0]]
            self.cloud.item[change[0]] = change[1]
            with self.assertRaises(release.PolicyError):
                self.run_release()
            self.cloud.item[change[0]] = old
        with self.assertRaises(release.PolicyError):
            self.run_release(run='200')
        self.assertEqual(self.cloud.writes, [])

    def test_corrupt_extra_missing_duplicate_partial_or_wrong_flag_rejected(self):
        self.run_release()
        original = copy.deepcopy(self.cloud.item)
        def mutate(kind):
            items = self.cloud.item['assets']
            if kind == 'missing':
                items.pop()
            elif kind in ('extra', 'duplicate'):
                items.append(dict(items[0], name='extra.zip' if kind == 'extra' else items[0]['name']))
            elif kind == 'flag':
                self.cloud.item['prerelease'] = False
            else:
                items[0][kind] = {'digest': None, 'size': 0, 'state': 'starter'}[kind]
        for kind in ['extra', 'duplicate', 'digest', 'size', 'missing', 'state', 'flag']:
            with self.subTest(kind=kind):
                self.cloud.item = copy.deepcopy(original)
                self.cloud.writes = []
                mutate(kind)
                with self.assertRaises(release.PolicyError):
                    self.run_release(create=False)
                self.assertEqual(self.cloud.writes, [])

    def test_wrong_ref_during_and_after_publish_detected(self):
        self.cloud.after_upload = lambda: setattr(self.cloud, 'ref', OTHER)
        with self.assertRaises(release.PolicyError):
            self.run_release()
        self.assertNotIn('publish', self.cloud.writes)
        self.cloud = Store()
        self.cloud.after_publish = lambda: setattr(self.cloud, 'ref', OTHER)
        with self.assertRaises(release.PolicyError):
            self.run_release()

    def test_annotated_tag_peels_to_commit(self):
        api = release.GitHub(REPO, 'test')
        with mock.patch.object(api, 'request', side_effect=[
            {'object': {'type': 'tag', 'sha': OTHER}}, {'object': {'type': 'commit', 'sha': SHA}}
        ]) as calls:
            self.assertEqual(api.tag(TAG), SHA)
            self.assertEqual(calls.call_count, 2)

    def test_unrelated_or_empty_files_never_become_assets(self):
        self.files(TAG)
        (self.root / 'stray.idsig').write_text('sidecar')
        self.assertEqual(len(release.inventory(TAG, self.root)), 2)
        (self.root / f'Journal-{TAG}-ios.ipa').write_bytes(b'')
        with self.assertRaises(release.PolicyError):
            release.inventory(TAG, self.root)

    def test_local_cli_plan_uses_no_token_and_publishes_nothing(self):
        files = self.files(TAG)
        result = subprocess.run([sys.executable, ROOT/'scripts/release/publish_verified.py', '--plan',
                                 '--directory', self.root], env={'TAG':TAG}, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(files[f'Journal-{TAG}-ios.ipa'].digest, result.stdout)
        self.assertEqual(len(list(self.root.iterdir())), 2)


class Evidence(unittest.TestCase):
    def data(self, flow):
        names = receipts.EXPECTED_JOBS[flow]
        run = dict(id=19, run_attempt=2, head_sha=SHA, path='.github/workflows/'+flow, status='completed',
                   conclusion='success', event='workflow_dispatch', head_branch='main', repository={'full_name':REPO,'id':51},
                   head_repository={'full_name':REPO,'id':51})
        def completed_steps(name):
            keys = (receipts.CI_STEPS[name] if flow==receipts.CI else
                    receipts.APPLE_STEPS if name.startswith('apple (') else receipts.ANDROID_STEPS)
            return [dict(name=k,conclusion='success') for k in keys]
        jobs = dict(total_count=len(names), jobs=[dict(name=j, conclusion='success', steps=completed_steps(j)) for j in names])
        arts = dict(total_count=4, artifacts=[dict(name='widget-v2-'+s+'-19', expired=False, size_in_bytes=20,
                    id=i+1, created_at='2026-12-24T20:16:21Z', digest='sha256:'+'1'*64,
                    workflow_run=dict(id=19,head_sha=SHA,repository_id=51,head_repository_id=51))
                    for i,s in enumerate(['ios-render-iPad', 'ios-render-iPhone', 'android-pixel_tablet', 'android-pixel_6'])])
        return run, jobs, arts

    def check(self, flow, inputs):
        run, jobs, arts = inputs
        def read(method, path):
            self.assertEqual(method, 'GET')
            if 'workflows/' in path:
                self.assertIn('head_sha='+SHA, path)
                return dict(workflow_runs=[run])
            return jobs if '/jobs?' in path else arts
        return receipts.receipt(read, REPO, flow, SHA)

    def test_full_workflow_receipts(self):
        for wf in [receipts.CI, receipts.WIDGETS]:
            self.assertEqual(self.check(wf, self.data(wf)), '19/2')

    def test_missing_expired_partial_wrong_sha_untrusted_skipped_never_reused(self):
        for k in ['expired', 'partial', 'fork', 'path', 'sha', 'event', 'job', 'skipped', 'incomplete']:
            a, b, c = self.data(receipts.WIDGETS)
            if k == 'expired': c['artifacts'][0]['expired'] = True
            if k == 'partial': c['artifacts'].pop()
            if k == 'fork': a['head_repository'] = {'full_name':'other/fork'}
            if k == 'path': a['path'] = '.github/workflows/other.yml'
            if k == 'sha': a['head_sha'] = OTHER
            if k == 'event': a['event'] = 'pull_request'
            if k == 'job': b['jobs'].pop()
            if k == 'skipped': b['jobs'][0]['conclusion'] = 'skipped'
            if k == 'incomplete': b['total_count'] += 1
            with self.subTest(k=k):
                self.assertEqual(self.check(receipts.WIDGETS,(a,b,c)), '')
        a,b,c = self.data(receipts.CI)
        a['head_branch'] = 'feature'
        self.assertEqual(self.check(receipts.CI,(a,b,c)), '')


    def test_exact_native_rerun_with_duplicate_names_and_nonquality_skips(self):
        a,b,c=self.data(receipts.WIDGETS)
        # #40 iPad rerun published a new full artifact under the same name.
        older=copy.deepcopy(c['artifacts'][0])
        older.update(id=100,created_at='2026-12-24T19:58:00Z',expired=False)
        newer=c['artifacts'][0]
        newer['id']=200
        c['artifacts'].append(older)
        c['total_count']+=1
        for j in b['jobs']:
            j['steps'].append(dict(name='Read simulator state and stop disposable runner device',conclusion='skipped'))
        chosen=receipts.native_artifacts(c,19,SHA,51)
        self.assertIn(200,{x['id'] for x in chosen})
        self.assertNotIn(100,{x['id'] for x in chosen})
        self.assertEqual(self.check(receipts.WIDGETS,(a,b,c)),'19/2')
        # A previous attempt cannot stand in for expired/corrupt latest proof.
        for change in [('expired',True),('digest',None),('workflow_run',{'id':19,'head_sha':OTHER})]:
            k,v=change
            old=newer[k]
            newer[k]=v
            self.assertEqual(self.check(receipts.WIDGETS,(a,b,c)),'')
            newer[k]=old
        for j in b['jobs']:
            if j['name'].startswith('android ('):
                j['steps']=[dict(name=n,conclusion='success') for n in receipts.ANDROID_LEGACY_STEPS]
        self.assertEqual(self.check(receipts.WIDGETS,(a,b,c)),'19/2')
        verify=next(j for j in b['jobs'] if j['name']=='apple (iPad)')['steps'][0]
        verify['conclusion']='skipped'
        self.assertEqual(self.check(receipts.WIDGETS,(a,b,c)),'')


class InstallerMetadata(unittest.TestCase):
    def test_apk_exact_package_both_versions(self):
        badging = "package: name='eugggeneee.journal' versionCode='103' versionName='1.1.1' platformBuildVersionName='16'"
        identity.apk(badging, '1.1.1', '103')
        for bad in [badging.replace("journal'", "other'"), badging.replace('103','102'), badging.replace('1.1.1','1.2.0')]:
            with self.assertRaises(ValueError):
                identity.apk(bad, '1.1.1', '103')

    def test_final_ipa_checks_runner_extension_uti_and_numeric_version(self):
        for defect in ['', 'runner', 'ext', 'uti', 'empty', 'identifier', 'extra', 'point',
                       'runner-group', 'ext-group', 'runner-der', 'ext-der',
                       'missing-der', 'duplicate-slot', 'malformed-der', 'wrong-architecture']:
            with self.subTest(defect=defect), tempfile.TemporaryDirectory() as d:
                path = Path(d)/'app.ipa'
                with zipfile.ZipFile(path, 'w') as archive:
                    for name, bid, root in [('Runner','eugggeneee.journal','Payload/Runner.app/'),
                            ('JournalWidgets','eugggeneee.journal.widgets','Payload/Runner.app/PlugIns/JournalWidgets.appex/')]:
                        info=dict(CFBundleExecutable=name, CFBundleIdentifier='wrong' if defect=='identifier' else bid,
                                  CFBundleShortVersionString='1.1.1', CFBundleVersion='22')
                        if name=='Runner':
                            info['UTExportedTypeDeclarations']=[dict(UTTypeIdentifier='eugggeneee.journal.backup',
                                UTTypeTagSpecification={'public.filename-extension':['bad' if defect=='uti' else 'journal']})]
                        else:
                            info['NSExtension']={'NSExtensionPointIdentifier':'x' if defect=='point' else 'com.apple.widgetkit-extension'}
                        if (name,defect) in [('JournalWidgets','ext'),('Runner','runner')]:
                            info['CFBundleVersion']='21'
                        archive.writestr(root+'Info.plist', plistlib.dumps(info))
                        wrong = {GROUP_KEY: ['group.other']}
                        groups = wrong if (name, defect) in [('Runner','runner-group'),
                            ('JournalWidgets','ext-group')] else {GROUP_KEY: [GROUP]}
                        der = wrong if (name, defect) in [('Runner','runner-der'),
                            ('JournalWidgets','ext-der')] else groups
                        executable = signed_binary(
                            xml_rights=groups, der_rights=der,
                            omit_der=defect=='missing-der',
                            duplicate=defect=='duplicate-slot',
                            der=b'bad' if defect=='malformed-der' else None)
                        if defect=='wrong-architecture':
                            executable = executable[:4] + b'\0'*4 + executable[8:]
                        archive.writestr(root+name, b'' if defect=='empty' else executable)
                    if defect=='extra':
                        archive.writestr('Payload/Runner.app/PlugIns/Other.appex/Info.plist', b'bad')
                with (self.assertRaises(ValueError) if defect else contextlib.nullcontext()):
                    identity.ipa(path, '1.1.1','22')




class TransferAndRetry(unittest.TestCase):
    def test_exact_transferred_artifacts_before_any_write(self):
        import check_transfer
        import hashlib
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)
            names=[f'Journal-{TAG}-android.apk',f'Journal-{TAG}-ios.ipa']
            digests=[]
            for name in names:
                (root/name).write_text(name)
                digests.append(hashlib.sha256(name.encode()).hexdigest())
            with self.assertRaises(release.PolicyError):
                check_transfer.verify(TAG,root,'0'*64,digests[1])
            (root/'unexpected').write_text('sidecar')
            with self.assertRaises(release.PolicyError):
                check_transfer.verify(TAG,root,*digests)
            (root/'unexpected').unlink()
            check_transfer.verify(TAG,root,*digests)
            self.assertEqual((root/'SHA256SUMS.txt').read_text().splitlines(),
                             [h+'  '+n for h,n in zip(digests,names)])

    def test_bounded_only_known_remote_429_retry_before_signing(self):
        import build_android
        line="Could not GET 'https://repo.maven.apache.org/maven2/example.pom'. Received status code 429 from server: Too Many Requests"
        for msg, attempts in [(line,2), (line.replace('429','401'),1),
                              (line.replace('repo.maven.apache.org','example.test'),1),
                              (line+'\ne: file:/src/Test.kt:20:10 Type mismatch',1),
                              ('compiler raised 429',1)]:
            with self.subTest(msg=msg):
                runner=mock.Mock(side_effect=[(1,msg),(2,msg)])
                pause=mock.Mock()
                self.assertEqual(build_android.build(['flutter'],runner=runner,pause=pause),attempts)
                self.assertEqual(runner.call_count,attempts)
                self.assertEqual(pause.call_count,attempts-1)
        runner=mock.Mock(return_value=(0,line))
        self.assertEqual(build_android.build(['flutter'],runner=runner,pause=mock.Mock()),0)
        self.assertEqual(runner.call_count,1)




class WorkflowEntry(unittest.TestCase):
    @staticmethod
    def shell(title):
        workflow=(ROOT/'.github/workflows/release.yml').read_text()
        block=workflow.split('      - name: '+title+'\n',1)[1].split('        run: |\n',1)[1]
        return '\n'.join(line.removeprefix('          ') for line in block.split('\n\n',1)[0].splitlines())

    def test_quality_join_rejects_unproven_skips_failures_and_cancelled_jobs(self):
        cmd = self.shell('Не считать пропуск успешной проверкой')
        for actual in ('success','skipped','failure','cancelled'):
            for proof in ('true','false'):
                for source in ('ci','native'):
                    env={'META':'success','LOOKUP':'success','CI_RECEIPT':'false','CI_RESULT':'success',
                         'NATIVE_RECEIPT':'false','NATIVE_RESULT':'success','IOS_PREFLIGHT':'false'}
                    env[source.upper()+'_RESULT']=actual
                    env[source.upper()+'_RECEIPT']=proof
                    with self.subTest(actual=actual,proof=proof,source=source):
                        code=subprocess.run(['bash','-c',cmd],env=env,capture_output=True).returncode
                        self.assertEqual(code==0,(proof,actual) in [('true','skipped'),('false','success')])
        env={'META':'success','LOOKUP':'success','CI_RECEIPT':'','CI_RESULT':'success',
             'NATIVE_RECEIPT':'','NATIVE_RESULT':'skipped','IOS_PREFLIGHT':'true'}
        self.assertEqual(subprocess.run(['bash','-c',cmd],env=env).returncode,0)
        for gate in ('META','LOOKUP'):
            self.assertNotEqual(subprocess.run(['bash','-c',cmd],env={**env,gate:'failure'}).returncode,0)

    def test_user_dry_run_distribution_step_with_two_artifacts(self):
        import hashlib
        code=self.shell('Проверить манифест без сети, релиза или тега')
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)
            (root/'scripts').symlink_to(ROOT/'scripts',target_is_directory=True)
            out=root/'dist'
            out.mkdir()
            env=dict(PATH=os.environ['PATH'],TAG=TAG,GITHUB_STEP_SUMMARY=str(root/'summary'),PYTHONDONTWRITEBYTECODE='1')
            for key, suffix in [('APK_SHA256','android.apk'),('IPA_SHA256','ios.ipa')]:
                n=f'Journal-{TAG}-{suffix}'
                (out/n).write_text(n)
                env[key]=hashlib.sha256(n.encode()).hexdigest()
            result=subprocess.run(['bash','-euo','pipefail','-c',code],cwd=root,env=env,capture_output=True,text=True)
            self.assertEqual(result.returncode,0,result.stderr)
            manifest=(root/'summary').read_text()
            self.assertIn(env['APK_SHA256'],manifest)
            self.assertIn(env['IPA_SHA256'],manifest)
            self.assertEqual(len((out/'SHA256SUMS.txt').read_text().splitlines()),2)

    def test_write_job_and_attestation_not_reachable_from_dry_run_or_preflight(self):
        workflow=(ROOT/'.github/workflows/release.yml').read_text()
        header=workflow.split('  release:\n',1)[1].split('    permissions:',1)[0]
        self.assertIn('!inputs.dry_run',header)
        self.assertIn('!inputs.ios_preflight',header)
        for required in ['quality','android','ios','meta']:
            self.assertIn(f"needs.{required}.result == 'success'", header)
        rehearsal=workflow.split('  rehearsal:\n',1)[1].split('  release:\n',1)[0]
        self.assertNotIn('contents: write',rehearsal)
        self.assertNotIn('id-token: write',rehearsal)
        self.assertIn('artifact-ids:',rehearsal)
        self.assertIn('[[ "$source" == "$GITHUB_SHA" ]]',workflow)




class Transport(unittest.TestCase):
    def test_explicit_error_not_converted_to_absence_or_retried_write(self):
        class Reply:
            status=403
            def read(self): return b'{}'
        conn=mock.MagicMock()
        conn.getresponse.return_value=Reply()
        api=release.GitHub(REPO,'test-token')
        for method in ['GET','PATCH']:
            conn.reset_mock()
            with mock.patch.object(release.http.client,'HTTPSConnection',return_value=conn), self.assertRaises(release.PolicyError):
                api.request(method,'/releases/2',missing_ok=True)
            self.assertEqual(conn.request.call_count,1)
        Reply.status=404
        with mock.patch.object(release.http.client,'HTTPSConnection',return_value=conn):
            self.assertIsNone(api.request('GET','/releases/2',missing_ok=True))
            with self.assertRaises(release.PolicyError):
                api.request('POST','/releases',value={'draft':True},missing_ok=True)
        for status in (301,307,429,502,503,504):
            Reply.status=status
            conn.reset_mock()
            with mock.patch.object(release.http.client,'HTTPSConnection',return_value=conn), self.assertRaises(release.PolicyError):
                api.request('POST','/releases',value={'draft':True})
            self.assertEqual(conn.request.call_count,1)

    def test_can_resume_owned_draft_and_upload_to_expected_id_not_an_external_link(self):
        api=release.GitHub(REPO,'test-token')
        with mock.patch.object(api,'request',side_effect=[None,[{'id':7,'tag_name':TAG,'draft':True}]]) as calls:
            self.assertTrue(api.get(TAG)['draft'])
            self.assertEqual(calls.call_count,2)
        class C:
            host=path=body=headers=None
            def __init__(self,host,timeout): self.host=host
            def request(self,method,path,body,headers):
                C.host,C.path,C.headers,C.body=self.host,path,headers.copy(),body.read()
            def getresponse(self):
                response=mock.Mock(status=201)
                response.read.return_value=b'{"id":10}'
                return response
            def close(self): pass
        with tempfile.TemporaryDirectory() as d:
            path=Path(d)/'app.ipa'
            path.write_bytes(b'123')
            with mock.patch.object(release.http.client,'HTTPSConnection',C):
                api.upload(7,release.Installer(path,3,'sha256:testfixture'))
        self.assertEqual((C.host,C.path,C.body),('uploads.github.com',f'/repos/{REPO}/releases/7/assets?name=app.ipa',b'123'))
        self.assertEqual(C.headers['Content-Length'],'3')

    def test_once_only_notifications_gated_on_publisher_output(self):
        # If a stable release is already verified, its retries cannot dispatch gallery/feed again.
        w=(ROOT/'.github/workflows/release.yml').read_text()
        self.assertIn("steps.followups.outputs.feed == 'true'",w)
        self.assertIn("steps.followups.outputs.gallery == 'true'",w)
        gallery=w.split('      - name: Собрать галерею стабильного релиза',1)[1].split('      - name:',1)[0]
        self.assertNotIn('continue-on-error: true',gallery)
        import stable_dispatch as f
        get=mock.Mock(side_effect=AssertionError('unexpected network'))
        self.assertEqual(f.pending(get,91,1,'published'),{'feed','gallery'})
        self.assertEqual(f.pending(get,91,1,'existing'),set())
        self.assertEqual(f.pending(get,91,1,'recovered'),{'feed','gallery'})
        batch={'jobs':[{'name':'Публикация релиза','steps':[
            {'name':f.STEPS['feed'],'conclusion':'success'},
            {'name':f.STEPS['gallery'],'conclusion':'failure'}]}]}
        reads=mock.Mock(return_value=batch)
        self.assertEqual(f.pending(reads,91,2,'recovered'),{'gallery'})
        self.assertEqual(reads.call_args.args[1],'/actions/runs/91/attempts/1/jobs?per_page=100&page=1')
        batch['jobs'][0]['steps'][1]['conclusion']='success'
        self.assertEqual(f.pending(reads,91,2,'recovered'),set())



if __name__ == '__main__':
    unittest.main()
