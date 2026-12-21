"""Offline release policy checks; the workflow commands see only stub git/gh."""
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest

ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = (ROOT / '.github/workflows/release.yml').read_text(encoding='utf-8')
SCRIPT = (ROOT / 'scripts/release/make-keystore.sh').read_text(encoding='utf-8')
SHA = 'a' * 40
OTHER = 'b' * 40
TAG = 'v9.9.9-beta.1'
CERT = 'ee7b10435966fb6bfc490dad3a22b906c06ad8d4fe05901e53071e3f516c8677'


def step(title):
    return '\n'.join(line.removeprefix('          ') for line in WORKFLOW.split(
        '      - name: ' + title + '\n', 1)[1].split('        run: |\n', 1)[1]
        .split('\n      - ', 1)[0].splitlines())


class ReleasePolicyTests(unittest.TestCase):
    def simulate(self, remote, *, create_tag=False, tag=TAG, posted=False, annotated=False, after=SHA):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root/'dist').mkdir()
            (root/'bin').mkdir()
            for name in (f'Journal-{tag}-android.apk',f'Journal-{tag}-ios.ipa','SHA256SUMS.txt'):
                (root/'dist'/name).write_text('fixture')
            git = root/'bin/git'
            git.write_text("""#!/bin/bash
set -eu
[[ "$1" == ls-remote ]] || exit 99
if [[ -f created ]]; then current="$AFTER"; else current="$REMOTE"; fi
[[ -n "$current" ]] || exit 2
if [[ "$ANNOTATED" == yes ]]; then
  printf '%s\trefs/tags/%s\n' "$TAG_OBJECT" "$TAG"
  printf '%s\trefs/tags/%s^{}\n' "$current" "$TAG"
else
  printf '%s\trefs/tags/%s\n' "$current" "$TAG"
fi
""")
            gh = root/'bin/gh'
            gh.write_text("""#!/bin/bash
set -eu
[[ "$1" == release ]] || exit 99
case "$2" in
  view) [[ "$POSTED" == yes ]];;
  create)
    [[ "$POSTED" == no ]] || exit 99
    printf '%s\n' "$@" > calls
    : > created;;
  *) exit 99;;
esac
""")
            for path in (git,gh):
                path.chmod(0o700)
            env = dict(os.environ, PATH=f"{root/'bin'}:{os.environ['PATH']}", REMOTE=remote,
                       AFTER=after, TAG=tag, RELEASE_SHA=SHA, CREATE_TAG=str(create_tag).lower(),
                       POSTED='yes' if posted else 'no', ANNOTATED='yes' if annotated else 'no',
                       TAG_OBJECT='c'*40)
            result = subprocess.run(['/bin/bash','-c',step('Создать релиз и приложить файлы')],
                                    cwd=root, env=env, capture_output=True, text=True)
            return result, (root/'calls').read_text().splitlines() if (root/'calls').exists() else []

    def test_existing_unpublished_matching_annotated_tag_can_publish(self):
        result, calls = self.simulate(SHA, annotated=True)
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertIn('--verify-tag',calls)

    def test_existing_published_is_not_modified(self):
        result,calls=self.simulate(SHA,posted=True)
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual(calls,[])

    def test_wrong_or_missing_existing_tag_is_rejected(self):
        for remote in (OTHER,''):
            result,calls=self.simulate(remote)
            self.assertNotEqual(result.returncode,0)
            self.assertEqual(calls,[])

    def test_new_beta_uses_single_create_for_built_sha_and_verifies_it(self):
        result,calls=self.simulate('',create_tag=True)
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual(calls[calls.index('--target')+1],SHA)
        result,_=self.simulate('',create_tag=True,after=OTHER)
        self.assertNotEqual(result.returncode,0)

    def test_new_stable_is_latest_and_requires_built_sha(self):
        tag = 'v9.9.9'
        result, calls = self.simulate('', create_tag=True, tag=tag)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(calls[calls.index('--target') + 1], SHA)
        self.assertIn('--latest', calls)
        self.assertNotIn('--prerelease', calls)
        for before, after in ((SHA, SHA), ('', OTHER)):
            result, _ = self.simulate(before, create_tag=True, tag=tag, after=after)
            self.assertNotEqual(result.returncode, 0)

    def test_only_installers_attached(self):
        for tag in ('v9.9.9', 'v9.9.9-beta.1', 'v9.9.9-rc.1'):
            result, calls = self.simulate('', create_tag=True, tag=tag)
            self.assertEqual(result.returncode, 0, result.stderr)
            start = calls.index(tag) + 1
            self.assertEqual(calls[start:calls.index('--target')], [
                f'dist/Journal-{tag}-android.apk', f'dist/Journal-{tag}-ios.ipa'])

    def test_new_beta_refuses_existing_tag(self):
        result,calls=self.simulate(SHA,create_tag=True)
        self.assertNotEqual(result.returncode,0)
        self.assertEqual(calls,[])

    def test_public_signing_fails_without_secrets_for_all_tags(self):
        with TemporaryDirectory() as tmp:
            result=subprocess.run(['/bin/bash','-c',step('Подпись APK')],cwd=tmp,
                env={'PATH':os.environ['PATH'],'TAG':TAG},capture_output=True,text=True)
            self.assertNotEqual(result.returncode,0)
            self.assertIn('публичного APK',result.stderr)
            self.assertFalse(any((Path(tmp)/'dist').iterdir()))

    def test_signing_checks_verified_certificate_and_cleans_temp(self):
        variants = [
            ('Signer #1', CERT, '1', 'true', 'true', True),
            ('V3.0 Signer:', CERT, '1', 'true', 'true', True),
            ('V3.0 Signer:', OTHER, '1', 'true', 'true', False),
            ('Unknown signer', CERT, '1', 'true', 'true', False),
            ('Signer #1', CERT, '2', 'true', 'true', False),
            ('V3.0 Signer:', CERT, '1', 'false', 'true', False),
            ('V3.0 Signer:', CERT, '1', 'true', 'false', False),
        ]
        for signer, cert, count, v2, v3, ok in variants:
            with self.subTest(signer=signer, cert=cert, count=count, v2=v2, v3=v3), TemporaryDirectory() as tmp:
                root=Path(tmp)
                tools=root/'sdk/build-tools/36'
                tools.mkdir(parents=True)
                zap=tools/'zipalign'
                zap.write_text('#!/bin/bash\ntouch "${@: -1}"\n')
                apksigner=tools/'apksigner'
                apksigner.write_text("""#!/bin/bash
set -eu
case "$1" in
  sign)
    [[ "$KS_PASS" == fixture && "$KEY_PASSWORD" == fixture ]]
    while [[ "$1" != --out ]]; do shift; done
    printf fixture > "$2";;
  verify)
    [[ "$2" == --verbose && "$3" == --print-certs ]]
    printf 'Verified using v2 scheme (APK Signature Scheme v2): %s\n' "$V2"
    printf 'Verified using v3 scheme (APK Signature Scheme v3): %s\n' "$V3"
    printf 'Number of signers: %s\n' "$COUNT"
    printf '%s certificate SHA-256 digest: %s\n' "$SIGNER" "$CERT";;
  *) exit 99;;
esac
""")
                for path in (zap,apksigner):
                    path.chmod(0o700)
                runner=root/'runner'
                runner.mkdir()
                env=dict(os.environ, TAG=TAG, RUNNER_TEMP=str(runner), ANDROID_HOME=str(root/'sdk'),
                         KEYSTORE_B64='Zml4dHVyZQ==', KEYSTORE_PASSWORD='fixture',
                         KEY_ALIAS='fixture', KEY_PASSWORD='', CERT=cert,
                         SIGNER=signer, COUNT=count, V2=v2, V3=v3)
                result=subprocess.run(['/bin/bash','-c',step('Подпись APK')],cwd=root,
                                      env=env,capture_output=True,text=True)
                self.assertEqual(result.returncode == 0,ok,result.stderr)
                self.assertEqual(list(runner.iterdir()),[])

    def test_post_publication_dispatches_are_independent_and_stable_only(self):
        publication, post_steps = WORKFLOW.split(
            '      - name: Создать релиз и приложить файлы\n        id: publication\n', 1)
        self.assertNotIn('gh workflow run altstore-feed.yml', publication)
        self.assertNotIn('gh workflow run screenshots.yml', publication)
        dispatches = [step for step in post_steps.split('\n      - name: ')[1:]
                      if 'gh workflow run ' in step]
        self.assertEqual(len(dispatches), 2)
        commands = {'gh workflow run altstore-feed.yml --ref main',
                    'gh workflow run screenshots.yml --ref main -f channel=stable -f release_tag="$TAG" -f source_sha="$RELEASE_SHA"'}
        stable_gate = ("if: ${{ !cancelled() && steps.publication.outcome == 'success'"
                       " && !contains(needs.meta.outputs.tag, '-') }}")
        for dispatch in dispatches:
            with self.subTest(dispatch=dispatch.splitlines()[0]):
                self.assertIn(stable_gate, dispatch)
                run, = (line.strip().removeprefix('run: ')
                        for line in dispatch.splitlines() if line.strip().startswith('run: '))
                self.assertIn(run, commands)
                commands.remove(run)
        self.assertFalse(commands)

    def test_static_certificate_and_secret_handling(self):
        self.assertIn(CERT,step('Подпись APK'))
        self.assertIn(CERT,SCRIPT)
        self.assertNotIn('--clobber',WORKFLOW)
        self.assertNotIn('release upload',WORKFLOW)
        self.assertNotIn('--body',SCRIPT)
        self.assertIn('-storepass:file',SCRIPT)
