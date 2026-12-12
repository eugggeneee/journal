"""Rotate the simulator hardware, not just Journal's UIKit interface."""
import hashlib
import io
import os
from pathlib import Path
import subprocess
import tarfile
import tempfile
from urllib.request import urlopen


VERSION = 'v0.16.1'
URL = f'https://github.com/lycorp-jp/sim-use/releases/download/{VERSION}/sim-use-{VERSION}.tar.gz'
SHA256 = '7669a9329b6f68aee4d2ff03d492c184446123733ae7009e3e246e6aa462022d'
_LIMIT = 40 * 1024 * 1024
_tool_dir = None


def prepare_rotation():
    global _tool_dir
    if _tool_dir is not None:
        return
    with urlopen(URL, timeout=30) as source:
        payload = source.read(_LIMIT + 1)
    if len(payload) > _LIMIT or hashlib.sha256(payload).hexdigest() != SHA256:
        raise ValueError('Simulator rotation utility failed archive integrity check')
    directory = tempfile.TemporaryDirectory(prefix='journal-sim-use-')
    with tarfile.open(fileobj=io.BytesIO(payload), mode='r:gz') as archive:
        archive.extractall(directory.name, filter='data')
    binary = Path(directory.name) / 'sim-use'
    if not binary.is_file() or not os.access(binary, os.X_OK):
        raise ValueError('Simulator rotation utility is not executable')
    _tool_dir = directory


def rotate_device(udid):
    if _tool_dir is None:
        raise ValueError('Simulator rotation utility is not ready')
    tool = Path(_tool_dir.name) / 'sim-use'
    result = subprocess.run(
        [str(tool), 'ios', 'rotate', 'landscape-right', '--device', udid, '--json'],
        check=True, capture_output=True, timeout=25, text=True,
    )
    print(f'Simulator rotation: {result.stdout.strip()}', flush=True)
