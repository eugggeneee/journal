"""Fail-closed proof of a real alternate icon and its persisted restart."""
from pathlib import Path
import sys

REQUIRED = (
    'Pre-start icon: default',
    'Initial icon: default',
    'Initial theme: auto followThemeIcon=true',
    'Persisted theme: teal followThemeIcon=true',
    'First-launch native icon: teal',
    'JOURNAL_PROBE_ACTIVE_TEAL',
    'Pre-relaunch native icon: teal',
    'Restored theme: teal followThemeIcon=true',
    'Relaunch native icon: teal',
    'JOURNAL_LAUNCHER_VERIFIED',
)


def verify(lines):
    observed = [line for line in lines if line.startswith((
        'Pre-start icon:', 'Initial icon:', 'Initial theme:', 'Persisted theme:', 'First-launch native icon:',
        'JOURNAL_PROBE_ACTIVE_', 'Pre-relaunch native icon:', 'Restored theme:',
        'Relaunch native icon:', 'JOURNAL_LAUNCHER_'))]
    if tuple(observed) != REQUIRED:
        raise ValueError('Missing, duplicate, reordered or incorrect icon restart evidence')
    launches = [i for i, line in enumerate(lines) if line == 'Starting Journal']
    if len(launches) != 2 or not (lines.index(REQUIRED[0]) < launches[0] < lines.index(REQUIRED[1])
                                 < lines.index(REQUIRED[5]) < lines.index(REQUIRED[6])
                                 < launches[1] < lines.index(REQUIRED[7])):
        raise ValueError('Two distinct native process launches are required')


if __name__ == '__main__':
    verify(Path(sys.argv[1]).read_text().splitlines())
    print('Verified actual native teal before and after restart with persisted production settings')
