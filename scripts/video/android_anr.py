"""Observe retained and live am_anr records on a single disposable motion AVD."""
import hashlib
import re
import subprocess

OPTIONS = ['logcat','-b','events','-v','threadtime']
TAGS = ['-s','am_anr']
FILES = ('android-anr-before.log','android-anr-live.log','android-anr-after.log')


def _clean(path,serial):
    if not path.is_file() or path.is_symlink():
        raise ValueError(f'Missing original AVD evidence: {path.name}')
    raw = path.read_bytes()
    for row in raw.splitlines():
        if row.strip() and not re.fullmatch(rb'-+ (?:beginning of|switch to) events',row.strip()):
            # Filter selects only am_anr. Fail closed even on unknown output.
            raise ValueError(f'Android ANR event or invalid log on {serial} ({path.name}): {row[:512]!r}')
    return hashlib.sha256(raw).hexdigest()


def evidence(out, serial):
    if not re.fullmatch(r'emulator-[0-9]+',serial):
        raise ValueError('Expected the motion AVD serial')
    return dict(serial=serial,sha256={name:_clean(out/name,serial) for name in FILES})


class AnrWindow:
    def __init__(self,out,serial):
        if not re.fullmatch(r'emulator-[0-9]+',serial):
            raise ValueError('Expected the motion AVD serial')
        self.out, self.serial, self.cmd, self.proc = out,serial,['adb','-s',serial,*OPTIONS],None

    def snapshot(self,name):
        with (self.out/name).open('xb') as f:
            subprocess.run([*self.cmd,'-d',*TAGS],stdout=f,check=True,timeout=8)

    def start(self):
        # Preflight already requires a clean events buffer on this new AVD.
        # Keep a reader alive: the circular buffer could roll during the tour.
        self.snapshot(FILES[0])
        _clean(self.out/FILES[0],self.serial)
        with (self.out/FILES[1]).open('xb') as f:
            self.proc = subprocess.Popen([*self.cmd,*TAGS],stdout=f)

    def stop(self):
        if self.proc is not None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait(timeout=5)
            self.proc = None

    def finish(self):
        # The synchronous tail covers records not yet delivered to the reader.
        self.snapshot(FILES[2])
        if self.proc is None or self.proc.poll() is not None:
            raise RuntimeError(f'Lost ANR log stream on {self.serial}')
        self.stop()
        return evidence(self.out,self.serial)
