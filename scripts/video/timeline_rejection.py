"""Short-lived, explicitly rejected native evidence; never a publishable video."""
import hashlib
import json
import math
from pathlib import Path
import re
import shutil
import stat
import tempfile


def require(ok, message):
    if not ok:
        raise ValueError(message)


def number(value):
    # The raw ffprobe strings are retained separately; make the summary valid
    # JSON even when an actual timing value is non-finite.
    return value if math.isfinite(value) else str(value)


def describe(values, duration):
    """Report original decoder order and actual indices without sorting or repair."""
    pairs = [(i-1, i, a, b, b-a) for i, (a, b) in enumerate(zip(values, values[1:]), 1)
             if math.isfinite(a) and math.isfinite(b) and math.isfinite(b-a)]
    def row(pair):
        if pair is None:
            return None
        i, j, a, b, gap = pair
        return {'previousIndex': i, 'index': j, 'previousSeconds': a,
                'seconds': b, 'deltaSeconds': gap}
    first = values[0] if values else None
    last = values[-1] if values else None
    nonfinite = [i for i, v in enumerate(values) if not math.isfinite(v)]
    return {'frameCount': len(values), 'durationSeconds': number(duration),
            'firstSeconds': number(first) if first is not None else None,
            'lastSeconds': number(last) if last is not None else None,
            'nonFiniteCount':len(nonfinite), 'nonFiniteIndices':nonfinite[:32],
            'firstNonIncreasingPair': row(next((p for p in pairs if p[-1] <= 0), None)),
            'firstExcessiveGapPair': row(next((p for p in pairs if p[-1] > 2), None)),
            'minimumAdjacentPair': row(min(pairs, key=lambda p:p[-1], default=None)),
            'maximumAdjacentPair': row(max(pairs, key=lambda p:p[-1], default=None)),
            'firstTooEarlyIndex': 0 if first is not None and first < -.01 else None,
            'firstTooLateIndex': 0 if first is not None and first > 2 else None,
            'lastOutsideDurationIndex': len(values)-1 if last is not None and last > duration+.1 else None,
            'tailGapTooLargeIndex': len(values)-1 if last is not None and duration-last > 2 else None}


def sha(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def retain(path, probe_bytes, summary, reason, context):
    """Copy only the offending untouched portrait chapter and exact probe stdout.

    This is never a completion manifest. The failure directory appears only
    after every diagnostic file has been independently read back.
    """
    output = Path(context['directory'])
    identity = context['identity']
    from video_manifest import validate_identity
    validate_identity(identity, identity['key'])
    chapter = context['chapter']
    require(identity['platform'] == 'ios' and identity['profile'] == 'phone-portrait'
            and re.fullmatch(r'chapter-\d{3}\.mp4', path.name)
            and chapter['file'] == path.name and path.parent.parent == output.parent
            and output.name == 'video-rejected'
            and re.fullmatch(r'[1-9]\d*', context['run'])
            and re.fullmatch(r'[1-9]\d*', context['attempt']), 'Unexpected rejected diagnostic identity')
    require(not path.is_symlink() and stat.S_ISREG(path.lstat().st_mode)
            and path.stat().st_size > 0 and isinstance(probe_bytes, bytes) and probe_bytes,
            'Missing original rejected chapter or probe stdout')
    require(not output.exists() and not output.is_symlink()
            and output.parent.is_dir() and not output.parent.is_symlink(),
            'Refusing to overwrite rejected diagnostic output')
    temp = Path(tempfile.mkdtemp(dir=output.parent, prefix='native-rejected-'))
    try:
        size = path.stat().st_size
        digest = sha(path)
        native = temp/(path.stem+'.native-rejected.mp4')
        shutil.copyfile(path, native)
        require(native.stat().st_size == path.stat().st_size == size
                and sha(native) == sha(path) == digest, 'Rejected native byte readback mismatch')
        ffprobe = temp/'ffprobe.json'
        ffprobe.write_bytes(probe_bytes)
        probe_sha = hashlib.sha256(probe_bytes).hexdigest()
        require(ffprobe.stat().st_size == len(probe_bytes) and sha(ffprobe) == probe_sha,
                'Rejected probe stdout byte readback mismatch')
        receipt = {'schema':'journal-native-video-rejected-diagnostic-v1',
                   'status':'unverified-rejected', 'reason':reason, 'identity':identity,
                   'run':context['run'], 'attempt':context['attempt'], 'chapter':chapter,
                   'timeline':summary,
                   'original':{'originalName':path.name,'file':native.name,'bytes':size,'sha256':digest},
                   'ffprobe':{'file':ffprobe.name,'bytes':len(probe_bytes),'sha256':probe_sha},
                   'limits':'Rejected untouched native chapter; diagnostic only, never a successful capture or reusable media.'}
        record = temp/'diagnostic.json'
        record.write_text(json.dumps(receipt, ensure_ascii=False, indent=2, sort_keys=True, allow_nan=False)+'\n')
        require(json.loads(record.read_text()) == receipt, 'Rejected diagnostic receipt readback mismatch')
        require(not output.exists() and not output.is_symlink(), 'Rejected diagnostic output appeared concurrently')
        temp.rename(output)
    finally:
        if temp.exists():
            shutil.rmtree(temp)
    return receipt
