"""The publisher must receive exactly both original byte streams from this run."""
import os
from pathlib import Path
from publish_verified import PolicyError, inventory


def verify(tag, directory, apk, ipa):
    files = inventory(tag, directory)
    if set(p.name for p in directory.iterdir()) != files.keys():
        raise PolicyError('Unexpected files in the release downloads')
    lines = []
    for suffix, expected in [('android.apk',apk),('ios.ipa',ipa)]:
        name = f'Journal-{tag}-{suffix}'
        if files[name].digest != 'sha256:'+expected:
            raise PolicyError(f'Artifact differs from producer: {name}')
        lines.append(expected+'  '+name+'\n')
    (directory/'SHA256SUMS.txt').write_text(''.join(lines), encoding='utf-8')


if __name__ == '__main__':
    verify(os.environ['TAG'],Path('dist'),os.environ['APK_SHA256'],os.environ['IPA_SHA256'])
