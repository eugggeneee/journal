"""Artwork follows release source, including historical sparse checkouts."""
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/screenshots'))

from source_brand import source_logo


def git(root, *args, data=None):
    return subprocess.check_output(
        ['git', '-C', str(root), *args], input=data, text=True,
        stderr=subprocess.STDOUT).strip()


class SourceBrandTest(unittest.TestCase):
    def write(self, root, name, value):
        file = root / name
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(value)
        return file

    def test_prefers_modern_source_and_never_mixes_dark_artwork(self):
        with tempfile.TemporaryDirectory() as work:
            app = Path(work)
            self.write(app, 'docs/logo.png', b'legacy-light')
            self.write(app, 'docs/logo-dark.png', b'legacy-dark')
            modern = self.write(app, 'assets/brand/logo.png', b'new-light')
            with self.assertRaises(FileNotFoundError):
                source_logo(app)
            dark = self.write(app, 'assets/brand/logo-dark.png', b'new-dark')
            self.assertEqual(source_logo(app), modern)
            self.assertEqual(source_logo(app).with_name('logo-dark.png'), dark)
            self.assertEqual(dark.read_bytes(), b'new-dark')
            modern.unlink()
            with self.assertRaises(FileNotFoundError):
                source_logo(app)

    def test_legacy_light_only_and_no_recipe_checkout_fallback(self):
        with tempfile.TemporaryDirectory() as work:
            app = Path(work)
            with self.assertRaises(FileNotFoundError):
                source_logo(app)
            old = self.write(app, 'docs/logo.png', b'legacy-light')
            self.assertEqual(source_logo(app), old)

    def test_both_release_layouts_survive_every_sparse_source_checkout(self):
        patterns = []
        for workflow in ('screenshots.yml', 'app-android-screens.yml'):
            content = (ROOT / '.github/workflows' / workflow).read_text()
            blocks = re.findall(
                r'path: capture-app\n(?:[ ]+[^\n]+\n)*?'
                r'[ ]+sparse-checkout: \|\n((?: {12}[^\n]+\n)+)', content)
            self.assertEqual(len(blocks), 4 if workflow == 'screenshots.yml' else 1)
            for block in blocks:
                patterns.append('\n'.join(line.strip() for line in block.splitlines()) + '\n')

        with tempfile.TemporaryDirectory() as work:
            base = Path(work)
            source = base / 'source'
            source.mkdir()
            git(source, 'init', '-q')
            for name in ('user.name', 'user.email'):
                git(source, 'config', name, 'test@example.com')

            def commit():
                git(source, 'add', '.')
                git(source, 'commit', '-qm', 'layout fixture')
                return git(source, 'rev-parse', 'HEAD')

            self.write(source, 'docs/logo.png', b'legacy-stable-light')
            self.write(source, 'docs/logo-dark.png', b'legacy-stable-dark')
            self.write(source, 'docs/handbook/example.md', b'large handbook')
            stable = commit()
            self.write(source, 'docs/logo.png', b'legacy-beta-light')
            self.write(source, 'docs/logo-dark.png', b'legacy-beta-dark')
            beta = commit()
            for filename in ('logo.png', 'logo-dark.png'):
                (source / 'docs' / filename).unlink()
            self.write(source, 'assets/brand/logo.png', b'modern-light')
            self.write(source, 'assets/brand/logo-dark.png', b'modern-dark')
            self.write(source, 'design/penpot/example.penpot', b'large atlas')
            modern = commit()

            for index, pattern in enumerate(patterns):
                app = base / f'app-{index}'
                git(base, 'clone', '-q', '--no-checkout', str(source), str(app))
                git(app, 'sparse-checkout', 'set', '--no-cone', '--stdin', data=pattern)
                for sha, rel, artwork in (
                    (stable, 'docs/logo.png', b'legacy-stable'),
                    (beta, 'docs/logo.png', b'legacy-beta'),
                    (modern, 'assets/brand/logo.png', b'modern'),
                ):
                    git(app, 'checkout', '-q', '--detach', sha)
                    self.assertEqual(git(app, 'rev-parse', 'HEAD'), sha)
                    logo = source_logo(app)
                    self.assertEqual(logo.relative_to(app).as_posix(), rel)
                    self.assertEqual(logo.read_bytes(), artwork + b'-light')
                    self.assertEqual(
                        logo.with_name('logo-dark.png').read_bytes(), artwork + b'-dark')
                    self.assertFalse((app / 'docs/handbook/example.md').exists())
                    self.assertFalse((app / 'design/penpot/example.penpot').exists())
