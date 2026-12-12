#!/usr/bin/env python3
"""Gate an explicitly requested native video without conflating it with app smoke."""
import hashlib
import json
import re
import sys
from pathlib import Path


def document(path):
    if not path.is_file() or path.stat().st_size > 640_000:
        raise ValueError(f'Missing or invalid proof: {path.name}')
    return json.loads(path.read_bytes())


def valid_vision(directory, screen_evidence):
    from capture_ios import DIMENSIONS, digest, png_size
    from springboard_vision_fallback import live_small
    expected = {'vision-home-visible-small-timer', 'vision-home-visible-small-timer-after'}
    found = set()
    for row in screen_evidence:
        checkpoint = row.get('checkpoint')
        vision = row.get('vision')
        png = row.get('png')
        if (checkpoint not in expected or row.get('proofMethod') != 'native-display-vision'
                or row.get('springboard') is not True
                or not re.fullmatch(r'[0-9]{2}-vision-home-visible-small-timer(?:-after)?\.json', str(vision))
                or png != vision.removesuffix('.json') + '.png'):
            continue
        image = directory/png
        if not image.is_file() or image.is_symlink() or png_size(image) != DIMENSIONS:
            continue
        if digest(image) != row.get('pngSHA256'):
            continue
        if live_small(document(directory/vision)):
            found.add(checkpoint)
    return found == expected


def gate(output):
    runtime = document(output/'proof.json')
    directory = output/'springboard'
    probe = document(directory/'probe.json')
    commit = runtime.get('commit')
    if (runtime.get('schema') != 'journal-widgetkit-smoke/v1' or runtime.get('appGroupWrite') is not True
            or not re.fullmatch(r'[0-9a-f]{40}', str(commit))
            or probe.get('schema') != 'journal-widgetkit-springboard-probe/v1'
            or probe.get('commit') != commit or probe.get('model') != 'iPhone 17' or probe.get('os') != '26.2'):
        raise ValueError('Native media and exact runtime build do not match')
    screen_evidence = probe.get('screenEvidence', [])
    ax_verified = any(row.get('springboard') is True and row.get('ax') for row in screen_evidence)
    vision_verified = any(row.get('proofMethod') == 'native-display-vision' for row in screen_evidence) and valid_vision(directory, screen_evidence)
    if not (ax_verified or vision_verified):
        raise ValueError('No verified native SpringBoard state')
    for row in probe.get('confirmedClips', []):
        name = row.get('mp4')
        promised = row.get('sha256')
        if (row.get('kind') != 'timer' or row.get('screen') != 'home' or not row.get('confirmedBy')
                or not re.fullmatch(r'home-[a-z-]+\.mp4', str(name))
                or not re.fullmatch(r'[0-9a-f]{64}', str(promised))):
            continue
        if (row.get('proofMethod') == 'native-display-vision' and not vision_verified
                or row.get('proofMethod') != 'native-display-vision' and not ax_verified):
            continue
        path = directory/name
        if (not path.is_file() or path.is_symlink() or path.stat().st_size < 4096):
            continue
        with path.open('rb') as file:
            header = file.read(12)
            if header[4:8] != b'ftyp':
                continue
            file.seek(0)
            if hashlib.file_digest(file,'sha256').hexdigest() != promised:
                continue
        print(f'Confirmed one native Home clip: {name} ({commit})')
        return
    raise ValueError('No genuine, verified Home clip. A PNG or app-group pass is not a video.')


if __name__ == '__main__':
    gate(Path(sys.argv[1]))
