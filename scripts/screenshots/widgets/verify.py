"""Verify the exact widget artifact without decoding images on a publishing runner."""
import hashlib
import json
import os
from pathlib import Path
import sys


def verify(root, commit):
    frame = 'frames/pixel-10/'
    expected = {'mockups/widgets.webp','mockups/widgets-dark.webp',
                frame+'LICENSE.txt',frame+'NOTICE.txt',frame+'manifest.json'}
    expected.update(frame+axis+'/'+finish+'.png'
                    for axis in ['portrait','landscape']
                    for finish in ['indigo','frost','lemongrass','obsidian'])
    expected.update(f'raw/{platform}-{mode}-{index}.png'
                    for platform in ['pixel','iphone']
                    for mode in ['dark','light'] for index in range(5))
    paths = list(root.rglob('*'))
    if root.is_symlink() or any(p.is_symlink() or (not p.is_dir() and not p.is_file()) for p in paths):
        raise ValueError('Invalid file type')
    actual = {p.relative_to(root).as_posix() for p in paths if p.is_file()}
    if actual != expected | {'manifest.json'} or any(not 0<p.stat().st_size<16000000 for p in paths if p.is_file()):
        raise ValueError('Unexpected gallery file')
    meta=json.loads((root/'manifest.json').read_text())
    hashes={name:hashlib.sha256((root/name).read_bytes()).hexdigest() for name in expected}
    if meta['commit']!=commit or meta['files']!=hashes:
        raise ValueError('Incorrect gallery revision or digest')


if __name__=='__main__':
    verify(Path(sys.argv[1]),os.environ['GALLERY_SHA'])
