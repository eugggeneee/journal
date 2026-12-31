"""Run the actual capture generator against a real headless live Flutter binding."""
from pathlib import Path
import subprocess
import tempfile

from capture_input import native_input

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def run(app=ROOT, execute=subprocess.run):
    app = Path(app).resolve()
    template = (HERE / 'capture_input_live_probe.dart.in').read_text(encoding='utf-8')
    # The normal Flutter build uses this checkout's already locked packages.
    # Keep the generated test private to this invocation; never leave it in
    # the test matrix even when the probe fails.
    with tempfile.TemporaryDirectory(prefix='journal-native-input-', dir=app / 'test') as folder:
        fixture = Path(folder) / 'capture_input_live_probe_test.dart'
        fixture.write_text(native_input(template), encoding='utf-8')
        execute(['flutter', 'test', '--no-pub', '--reporter', 'expanded',
                 fixture.relative_to(app).as_posix()], cwd=app, check=True)


if __name__ == '__main__':
    run()
