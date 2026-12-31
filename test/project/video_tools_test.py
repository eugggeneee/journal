"""Hosted installer control-flow tests; fake archives are never native evidence."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import zipfile


ROOT = Path(__file__).resolve().parents[2]
INSTALLER = ROOT / 'scripts/video/ensure_tools.sh'
PINS = {
    'ffmpeg': (
        '9962f7b3c01af9ac89673c91df9ef998343a280ac0857c295e2d2a301820598a',
        '1e3026f19f8b8d67c5fa0987aa3bac376d45c7b0e0485dc22515fc011546f8c2',
    ),
    'ffprobe': (
        'fe81b028c213d6387a5c6b315692b3ceddcd31eb6dae55bbcae257a862573918',
        '272759075855b9d34a37b60dfef2274f599f12fe97735019aa5c763a2bf89e75',
    ),
}


class VideoToolsTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        self.runner = self.root / 'runner with spaces'
        self.runner.mkdir()
        self.pathfile = self.root / 'github-path'
        self.pathfile.touch()
        self.downloads = self.root / 'downloads'
        self.downloads.mkdir()
        for name in ('bash', 'mktemp', 'unzip', 'chmod', 'rm', 'shasum'):
            actual = shutil.which(name)
            self.assertIsNotNone(actual, name)
            (self.bin / name).symlink_to(actual)
        self.executable('uname', '#!/bin/bash\ncase "$1" in -s) echo Darwin;; -m) echo x86_64;; esac\n')
        self.executable('brew', '#!/bin/bash\necho "Unexpected Homebrew" >&2; exit 99\n')
        self.executable('curl', '''#!/bin/bash
set -euo pipefail
out=
url=
while [[ $# -gt 0 ]]; do
  case "$1" in
    --output) out=$2; shift ;;
    https://evermeet.cx/ffmpeg/*) url=$1 ;;
  esac
  shift
done
[[ -n "$out" && -n "$url" ]]
/bin/cp "$FIXTURES/${url##*/}" "$out"
''')
        self.env = os.environ | {
            'PATH': str(self.bin), 'RUNNER_TEMP': str(self.runner),
            'GITHUB_PATH': str(self.pathfile), 'GITHUB_ACTIONS': 'true',
            'RUNNER_ENVIRONMENT': 'github-hosted', 'FIXTURES': str(self.downloads),
        }

    def executable(self, name, content):
        path = self.bin / name
        path.write_text(content)
        path.chmod(0o700)

    def fake_archives(self, ffprobe_exit=0):
        source = INSTALLER.read_text()
        for tool, (zip_pin, binary_pin) in PINS.items():
            status = ffprobe_exit if tool == 'ffprobe' else 0
            data = f'#!/bin/bash\necho {tool}-fixture\nexit {status}\n'.encode()
            archive = self.downloads / f'{tool}-9.1.zip'
            with zipfile.ZipFile(archive, 'w') as bundle:
                bundle.writestr(tool, data)
            self.assertIn(zip_pin, source)
            self.assertIn(binary_pin, source)
            source = source.replace(zip_pin, hashlib.sha256(archive.read_bytes()).hexdigest())
            source = source.replace(binary_pin, hashlib.sha256(data).hexdigest())
        installer = self.root / 'fixture-installer.sh'
        installer.write_text(source)
        return installer

    def run_installer(self, installer=INSTALLER):
        return subprocess.run([shutil.which('bash'), str(installer)], env=self.env,
                              capture_output=True, text=True, timeout=15)

    def test_existing_tools_never_install(self):
        for tool in PINS:
            self.executable(tool, f'#!/bin/bash\necho {tool}-existing\n')
        result = self.run_installer()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('ffprobe-existing', result.stdout)
        self.assertIn('ffmpeg-existing', result.stdout)
        self.assertEqual(self.pathfile.read_text(), '')
        self.assertFalse(list(self.runner.iterdir()))

    def test_missing_local_tools_fail_before_network(self):
        self.env['GITHUB_ACTIONS'] = 'false'
        result = self.run_installer()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Install FFmpeg and ffprobe', result.stderr)
        self.assertFalse(list(self.runner.iterdir()))

    def test_intel_verified_pair_is_published_together(self):
        result = self.run_installer(self.fake_archives())
        self.assertEqual(result.returncode, 0, result.stderr)
        paths = self.pathfile.read_text().splitlines()
        self.assertEqual(len(paths), 1)
        directory = Path(paths[0])
        self.assertEqual(directory.parent, self.runner)
        self.assertEqual({p.name for p in directory.iterdir()}, set(PINS))
        self.assertIn('ffmpeg-fixture', result.stdout)
        self.assertIn('ffprobe-fixture', result.stdout)

    def test_original_pins_reject_untrusted_archives(self):
        self.fake_archives()
        result = self.run_installer()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('FAILED', result.stdout + result.stderr)
        self.assertEqual(self.pathfile.read_text(), '')

    def test_binary_mismatch_is_not_published(self):
        installer = self.fake_archives()
        current = installer.read_text()
        archive = self.downloads / 'ffprobe-9.1.zip'
        with zipfile.ZipFile(archive) as bundle:
            digest = hashlib.sha256(bundle.read('ffprobe')).hexdigest()
        installer.write_text(current.replace(digest, '0' * 64))
        result = self.run_installer(installer)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('FAILED', result.stdout + result.stderr)
        self.assertEqual(self.pathfile.read_text(), '')

    def test_failed_version_does_not_publish_partial_pair(self):
        result = self.run_installer(self.fake_archives(ffprobe_exit=7))
        self.assertEqual(result.returncode, 7)
        self.assertEqual(self.pathfile.read_text(), '')


if __name__ == '__main__':
    unittest.main()
