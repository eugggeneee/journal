"""Download and authenticate the four exact native widget ZIPs for the atlas.

The release/gallery gate supplies immutable artifact receipts. Work in a fresh
staging directory; publish extracted inputs locally only after all four archives
match their recorded sizes, SHA-256 digests and safe per-device layout.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import subprocess
import tempfile
import zipfile

DEVICES = ('iPhone', 'iPad', 'pixel_6', 'pixel_tablet')
RUN = 52191178118
REPO = 'eugggeneee/journal'
IDS = dict(zip(DEVICES, (18014037054, 18011454274, 18008263187, 18012350177)))
SHA = re.compile(r'sha256:[0-9a-f]{64}\Z')
# The production probe contains hundreds of already-compressed PNGs per device.
# Limit the total extraction footprint, while allowing historical proof files.
MAX_FILES = 12000
MAX_BYTES = 512 * 1024 * 1024


def require(condition, message):
    if not condition:
        raise ValueError(message)


def receipts(plan):
    """Require exact, non-interchangeable artifact IDs and full native names."""
    artifacts = plan['widgetArtifacts']
    require(type(artifacts) is dict and set(artifacts) == set(DEVICES),
            'Four exact widget device receipts required')
    for device in DEVICES:
        entry = artifacts[device]
        expected_name = (f'widget-v2-ios-render-{device}-{RUN}' if device in ('iPhone', 'iPad')
                         else f'widget-v2-android-{device}-{RUN}')
        require(type(entry['id']) is int and entry['id'] == IDS[device] and
                type(entry['run']) is int and entry['run'] == RUN and
                entry['name'] == expected_name and
                type(entry['size']) is int and 0 < entry['size'] <= MAX_BYTES and
                type(entry['jobId']) is int and entry['jobId'] > 0 and
                isinstance(entry['digest'], str) and SHA.fullmatch(entry['digest']),
                f'Invalid exact widget receipt: {device}')
    return artifacts


def check_zip(path: Path, receipt):
    require(path.is_file() and path.stat().st_size == receipt['size'],
            f'Artifact ZIP size mismatch: {path.name}')
    with path.open('rb') as stream:
        digest = hashlib.file_digest(stream, 'sha256').hexdigest()
    require(f'sha256:{digest}' == receipt['digest'], f'Artifact ZIP digest mismatch: {path.name}')


def extract_device(path: Path, root: Path, device: str):
    """Read CRC-checked members only under their exact device directory."""
    require(device in DEVICES and not (root / device).exists() and not (root / device).is_symlink(),
            'Invalid or duplicate device')
    with zipfile.ZipFile(path) as archive:
        members = archive.infolist()
        require(0 < len(members) <= MAX_FILES and sum(x.file_size for x in members) <= MAX_BYTES,
                f'Invalid artifact ZIP footprint: {device}')
        seen = set()
        for member in members:
            name = member.filename
            rel = PurePosixPath(name)
            # zipfile truncates filenames at NUL. Do not silently normalize
            # malformed names, absolute paths, dot components or backslashes.
            clean = name.rstrip('/')
            mode = stat.S_IFMT(member.external_attr >> 16)
            require(member.orig_filename == name and '\\' not in name and not rel.is_absolute() and
                    clean == rel.as_posix() and rel.parts and rel.parts[0] == device and
                    all(part not in ('', '.', '..') for part in clean.split('/')) and
                    (member.is_dir() or len(rel.parts) > 1) and
                    mode in (0, stat.S_IFDIR if member.is_dir() else stat.S_IFREG) and
                    not (member.flag_bits & 1), f'Unsafe widget ZIP member: {name!r}')
            require(rel not in seen, f'Duplicate widget ZIP member: {name!r}')
            seen.add(rel)
        require(PurePosixPath(f'{device}/manifest.json') in seen,
                f'Missing device manifest in widget ZIP: {device}')
        for member in members:
            target = root.joinpath(*PurePosixPath(member.filename).parts)
            if member.is_dir():
                target.mkdir(parents=True, exist_ok=True)
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                with archive.open(member) as source, target.open('xb') as destination:
                    shutil.copyfileobj(source, destination)
    require((root / device / 'manifest.json').is_file(), f'Missing device manifest: {device}')


def download_and_extract(plan_path: Path, output: Path, repository: str):
    require(repository == REPO, 'Unexpected GitHub repository')
    require(output.parent.is_dir() and not output.exists() and not output.is_symlink(),
            'Widget output must be a new directory')
    plan = json.loads(plan_path.read_text(encoding='utf-8'))
    artifacts = receipts(plan)
    # The archive gate checks release identity independently; this download is
    # scoped to the four pinned IDs even if a workflow input is manipulated.
    with tempfile.TemporaryDirectory(prefix='widget-artifacts-', dir=output.parent) as tmp:
        area = Path(tmp)
        extracted = area / 'extracted'
        extracted.mkdir()
        for device in DEVICES:
            receipt = artifacts[device]
            archive_path = area / f'{device}.zip'
            with archive_path.open('xb') as stream:
                subprocess.run(['gh', 'api', '--method', 'GET',
                                f'repos/{repository}/actions/artifacts/{receipt["id"]}/zip'],
                               stdout=stream, check=True)
            check_zip(archive_path, receipt)
            extract_device(archive_path, extracted, device)
            archive_path.unlink()
            print(f'Проверен архив {device}: {receipt["digest"]}')
        require(set(p.name for p in extracted.iterdir()) == set(DEVICES),
                'Unexpected widget extraction inventory')
        extracted.rename(output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('plan', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--repo', required=True)
    args = parser.parse_args()
    download_and_extract(args.plan, args.output, args.repo)


if __name__ == '__main__':
    main()
