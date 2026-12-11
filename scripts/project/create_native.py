"""Generate Flutter platform scaffolding without replacing Journal's dependency lock."""

import argparse
from pathlib import Path
import subprocess


ROOT = Path(__file__).resolve().parents[2]


def create_native(root: Path, platforms: str) -> None:
    lock = root / 'pubspec.lock'
    original = lock.read_bytes()
    try:
        subprocess.run(
            ['flutter', 'create', '--no-pub', f'--platforms={platforms}',
             '--org', 'eugggeneee', '--project-name', 'journal', '.'],
            cwd=root,
            check=True,
        )
    finally:
        # Flutter 3.50 replaces this file with an SDK-only seed even with --no-pub.
        if not lock.exists() or lock.read_bytes() != original:
            lock.write_bytes(original)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--platforms', choices=('android', 'ios', 'android,ios'),
                        default='android,ios')
    create_native(ROOT, parser.parse_args().platforms)
