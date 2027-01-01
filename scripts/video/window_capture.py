"""ScreenCaptureKit transport for hosted motion review only. No desktop fallback."""
from fractions import Fraction
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time

from native import Chapters, digest, read, require

READY = 'ScreenCaptureKit: complete sample appended'
TARGET = 'com.apple.CoreSimulator.SimDeviceType.iPhone-17'
RUNTIME = 'com.apple.CoreSimulator.SimRuntime.iOS-26-2'
SIZE = (1206, 2622)


def require_device(devices, device):
    booted = [(runtime,d) for runtime,rows in devices.items() for d in rows if d['state']=='Booted']
    require(len(booted)==1 and booted[0][0]==RUNTIME and
            re.fullmatch(r'[A-F0-9]{8}(?:-[A-F0-9]{4}){3}-[A-F0-9]{12}',device) and
            booted[0][1]['udid']==device and booted[0][1]['name']=='Journal pack' and
            booted[0][1]['deviceTypeIdentifier']==TARGET, 'Ambiguous or wrong booted simulator')


def capture_tool():
    tool = Path(os.environ['RUNNER_TEMP'])/'journal-window-capture'
    require(tool.is_file() and not tool.is_symlink(), 'Missing compiled ScreenCaptureKit tool')
    return tool


def geometry(ready, device, codec):
    w,h = ready['windowSize']
    x,y = ready['origin']
    require(ready['preflight'] is True and ready['window'] > 0 and
            ready['title'] in ('Journal pack','Journal pack – iOS 26.2','Journal pack - iOS 26.2') and
            ready['codec']==codec and ready['device']==device and
            all(type(v) is int for v in (w,h,x,y)) and
            0 <= x <= w-SIZE[0] <= 350 and 0 <= y <= h-SIZE[1] <= 550,
            'Invalid Simulator window receipt')


class AppleReview(Chapters):
    def check_device(self):
        devices = json.loads(read('xcrun','simctl','list','devices','--json',timeout=10))['devices']
        require_device(devices,self.device)

    def start(self):
        path = self.out/f'chapter-{len(self.parts)+1:03d}.mp4'
        self.current = dict(file=path.name, scenes=[], device=self.device, captureStage='device-check')
        try:
            self._start(path)
        except Exception as exc:
            # Even a complete-looking screenshot is not an accepted reference
            # unless the native screenshot command itself completed successfully.
            self.failure = repr(exc)
            raise

    def scene(self, key):
        try:
            return super().scene(key)
        except Exception as exc:
            # A mid-scene exit must not become a generic failure without
            # the recorder's actual native error. Retain only this chapter.
            self.failure = repr(exc)
            if self.current and re.fullmatch(r'chapter-\d+\.mp4',self.current.get('file','')):
                log = (self.out/self.current['file']).with_suffix('.log')
                if log.is_file() and not log.is_symlink():
                    try:
                        with log.open('rb') as trace:
                            trace.seek(max(0,log.stat().st_size-4096))
                            self.failure += '\n' + trace.read(4096).decode('utf-8',errors='replace')
                    except OSError:
                        pass
            raise

    def _start(self, path):
        require(self.size==SIZE and self.platform=='ios','ScreenCaptureKit requires native iPhone 17')
        self.check_device()
        tool = capture_tool()
        simulator = Path(read('xcode-select','-p'))/'Applications/Simulator.app'
        require(simulator.is_dir(), 'Selected Xcode has no Simulator GUI')
        screenshot = path.with_suffix('.png')
        ready = path.with_suffix('.mp4.ready')
        require(not any(f.exists() for f in (screenshot,path,ready,path.with_suffix('.mp4.pts.json'))),
                'Stale capture output')
        self.current['captureStage'] = 'reference-screenshot'
        read('xcrun','simctl','io',self.device,'screenshot',str(screenshot),timeout=12)
        self.current['captureStage'] = 'decode-reference'
        self.current['reference'] = digest(screenshot)
        with tempfile.TemporaryDirectory() as tmp:
            ref = Path(tmp)/'reference.bgra'
            read('ffmpeg','-v','error','-xerror','-i',str(screenshot),
                 '-pix_fmt','bgra','-f','rawvideo',str(ref),timeout=8)
            self.current['captureStage'] = 'recorder-first-frame'
            self.current['requested'] = time.monotonic()-self.wall_zero
            with path.with_suffix('.log').open('xb') as log:
                self.process = subprocess.Popen([str(tool),str(path),self.codec,str(ref),
                                                 str(simulator),self.device],
                    stdin=subprocess.PIPE,stdout=subprocess.DEVNULL,stderr=log)
            deadline = time.monotonic()+20
            while not ready.is_file():
                require(self.process.poll() is None, 'See Simulator chapter log for capture rejection')
                require(time.monotonic()<deadline, 'No complete ScreenCaptureKit sample')
                time.sleep(.025)
            geometry(json.loads(ready.read_text()), self.device, self.codec)
            self.current.update(started=time.monotonic()-self.wall_zero, firstFrame=READY,
                                ready=digest(ready))
        self.current.pop('captureStage')

    def stop(self):
        if self.process is None:
            return
        p,self.process = self.process,None
        self.current['ended'] = time.monotonic()-self.wall_zero
        try:
            require(p.poll() is None, 'ScreenCaptureKit exited before controlled stop')
            p.communicate(b'stop\n', timeout=25)
            require(p.returncode == 0 and self.current.get('firstFrame') == READY,
                    'ScreenCaptureKit or AVAssetWriter failed')
            self.check_device()
            path = self.out/self.current['file']
            self.current['ledger'] = digest(path.with_suffix('.mp4.pts.json'))
            self.parts.append(self.current)
            self.current = None
        finally:
            if p.poll() is None:
                p.kill()
                p.wait(timeout=5)


def verify_ticks(ready, ledger, frames, time_base):
    pts = ledger['ticks']
    scale = ready['scale']
    require(ledger == dict(ready,ticks=pts) and 'ticks' not in ready and
            type(scale) is int and scale > 0 and len(pts)==len(frames)>=3 and
            all(type(t) is int and t>=0 for t in pts) and pts[0]==ready['first'] and
            all(0 < b-a <= scale*2 for a,b in zip(pts,pts[1:])),
            'Invalid or incomplete ScreenCaptureKit timestamps')
    base = Fraction(time_base)
    require(base == Fraction(1,scale) and all(f['pts']==f['best_effort_timestamp']==t-pts[0]
            for f,t in zip(frames,pts)), 'Original complete samples differ from decoded MP4')


def verify_window(path, part, codec):
    def sidecar(suffix, key):
        f = path.with_suffix(suffix)
        require(not f.is_symlink() and digest(f)==part[key], 'Simulator proof changed')
        return f
    ready = json.loads(sidecar('.mp4.ready','ready').read_text())
    ledger = json.loads(sidecar('.mp4.pts.json','ledger').read_text())
    geometry(ready,part['device'],codec)
    result = json.loads(read('ffprobe','-v','error','-select_streams','v:0','-show_frames',
        '-show_entries','frame=pts,best_effort_timestamp:stream=time_base','-of','json',str(path),timeout=180))
    verify_ticks(ready,ledger,result['frames'],result['streams'][0]['time_base'])
    reference = sidecar('.png','reference')
    require(reference.read_bytes()[:24] == b'\x89PNG\r\n\x1a\n\0\0\0\rIHDR\0\0\x04\xb6\0\0\x0a\x3e',
            'Simulator reference must be a native 1206x2622 PNG')
    def rgb(f):
        data = subprocess.check_output(['ffmpeg','-v','error','-xerror','-i',str(f),
             '-frames:v','1','-pix_fmt','rgb24','-f','rawvideo','-'], timeout=30)
        require(len(data)==SIZE[0]*SIZE[1]*3, 'Incorrect decoded geometry')
        # Sample unscaled interior pixels, excluding the rounded hardware corners.
        return data[SIZE[0]*100*3:-SIZE[0]*100*3:41]
    a,b = rgb(reference),rgb(path)
    avg = sum(a)/len(a)
    require(sum((v-avg)**2 for v in a)>len(a)*100 and
            sum(abs(x-y) for x,y in zip(a,b))<len(a)*8, 'Missing or mismatched Simulator pixels')
