"""Reject a Pages publication if its inputs or the latest stable IPA changed."""
import argparse
import re
import subprocess
from pathlib import Path

from altstore_feed import latest_release, release_fingerprint

REVISION = re.compile(r'[a-f0-9]{40}')
FINGERPRINT = re.compile(r'[a-f0-9]{64}')
INPUTS = (
    '.github/workflows/altstore-feed.yml',
    'scripts/release/altstore_feed.py',
    'scripts/release/feed_publish_guard.py',
    'assets/brand/altstore-icon.png',
)


def current_inputs(root: Path, source: str, main: str) -> bool:
    if not REVISION.fullmatch(source) or not REVISION.fullmatch(main):
        raise ValueError('Ожидались полные Git SHA-1')

    def git(*args):
        return subprocess.run(['git', '-C', str(root), *args], capture_output=True, check=False)

    # The source was checked out from main by the verification job. Never deploy
    # an unreachable source or one from a different branch after a history change.
    if git('merge-base', '--is-ancestor', source, main).returncode != 0:
        return False

    def tree(revision):
        result = git('ls-tree', '-r', '-z', revision, '--', *INPUTS)
        if result.returncode != 0:
            raise RuntimeError(result.stderr.decode(errors='replace').strip())
        entries = {}
        for entry in result.stdout.split(b'\0'):
            if not entry:
                continue
            metadata, name = entry.split(b'\t', 1)
            mode, kind, oid = metadata.decode().split()
            if kind != 'blob' or mode not in ('100644', '100755') or not REVISION.fullmatch(oid):
                return None
            entries[name.decode()] = (mode, oid)
        return entries if set(entries) == set(INPUTS) else None

    before, after = tree(source), tree(main)
    # A badge, the project graph or unrelated code can change while the feed is
    # built. Compare only the complete set of tracked build/deploy inputs by OID.
    return before is not None and before == after


def current_for_pages(root: Path, source: str, main: str, expected_release: str,
                      get_release=latest_release) -> bool:
    if not FINGERPRINT.fullmatch(expected_release):
        raise ValueError('Ожидалась полная контрольная сумма релиза')
    if not current_inputs(root, source, main):
        return False
    # Do this after the Git comparison, immediately before deploy. If the stable
    # release has changed or its metadata is unusable, leave the last good feed.
    return release_fingerprint(get_release()) == expected_release


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--repo-dir', required=True, type=Path)
    parser.add_argument('--source', required=True)
    parser.add_argument('--main', required=True)
    parser.add_argument('--release-fingerprint', required=True)
    args = parser.parse_args()
    current = current_for_pages(args.repo_dir, args.source, args.main, args.release_fingerprint)
    print('true' if current else 'false')


if __name__ == '__main__':
    main()
