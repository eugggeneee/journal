"""One retry only for Gradle's explicit remote Maven rate limit, before signing."""
import argparse
from collections import deque
import re
import subprocess
import sys
import time

# Match the repository and the HTTP status in the *same* Gradle diagnostic.
LIMIT = re.compile(r"""(?i)(?:Could not (?:GET|HEAD)|Could not get resource)\s+['"]https://(?:repo\.maven\.apache\.org/maven2|dl\.google\.com/(?:dl/)?android/maven2|plugins\.gradle\.org/m2)/[^'"]+['"][^\n]{0,160}(?:status code\s+429\b|HTTP(?:/\d\.\d)?\s+429\b)""")
COMPILE_ERROR = re.compile(r'(?im)^(?:e: (?:file:|/)|[^\n]*\.(?:dart|java|kt):\d+[^\n]*(?:error|Error)|\s*Test failed\b)')


def invoke(cmd):
    # Bound memory even when Flutter prints a very long build log.
    tail = deque(maxlen=400)
    with subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as proc:
        for raw in proc.stdout:
            sys.stdout.buffer.write(raw)
            sys.stdout.buffer.flush()
            tail.append(raw[-8000:].decode(errors='replace'))
        return proc.wait(), ''.join(tail)


def build(argv, *, runner=invoke, pause=time.sleep):
    status, log = runner(argv)
    if status and LIMIT.search(log) and not COMPILE_ERROR.search(log):
        print('Maven dependency returned HTTP 429; retrying the same build once in 30 s.', flush=True)
        pause(30)
        status, _ = runner(argv)
    return status


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version', required=True)
    parser.add_argument('--native-version', required=True)
    parser.add_argument('--build-number', required=True)
    args = parser.parse_args()
    sys.exit(build(['flutter','build','apk','--release','--no-pub','--dart-define=JOURNAL_VERSION='+args.version,
                    '--build-name',args.native_version,'--build-number',args.build_number]))
