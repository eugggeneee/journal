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
    # Publication state transitions are exercised through the production adapter in
    # release_delivery_test.py. These checks cover access, signing and workflow wiring.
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
        for dispatch in dispatches:
            with self.subTest(dispatch=dispatch.splitlines()[0]):
                key = 'feed' if 'altstore-feed.yml' in dispatch else 'gallery'
                self.assertIn(f"steps.followups.outputs.{key} == 'true'", dispatch)
                self.assertIn("!contains(needs.meta.outputs.tag, '-')", dispatch)
                self.assertIn("steps.publication.outcome == 'success'", dispatch)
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
