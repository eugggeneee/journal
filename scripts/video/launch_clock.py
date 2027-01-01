"""Android launch proof on an isolated Pixel AVD. Never edit the source MP4.

AOSP frameworks/av@297eaacfa6, MPEG4Writer.cpp: reserved free atom, extended
mdat with an unfinished size, then length-prefixed AVC. A header, process,
file length or --verbose banner alone cannot establish first-frame readiness.
"""
from contextlib import contextmanager
import hashlib
import os
import json
import re
import secrets
import struct
import subprocess
import time

from native import Chapters, digest, read, require
import winscope

LIMIT = 1 << 20
TICK = 10000000  # Linux fs/proc/uptime.c truncates CLOCK_BOOTTIME to centiseconds.
READY = 'screenrecord: live mdat IDR'
# The host-side finalization delay is not a launch timing sample. A returned
# checkpoint has to witness the already-visible state, and the original movie
# must actually contain it. The a0f0f72 recording stopped with 3.556 s between
# the last original Winscope timestamp and stopClock; it ended on Settings.
RETURN_SETTLE_SECONDS = 2.0
RETURN_TAIL_SECONDS = 6.0  # additional to Chapters' regular 1.2 s dwell


@contextmanager
def seconds_on_avd(adb, shell=read):
    """AOSP Android 16 QPR2 SystemUI Clock.CLOCK_SECONDS, disposable Pixel only.

    Keep genuine status updates during an otherwise static cold splash. No
    emulator clock setting, screen overlay, input injection or encoder repeat.
    """
    require(os.getenv('GITHUB_ACTIONS') == 'true' and os.getenv('RUNNER_ENVIRONMENT') == 'github-hosted'
            and len(adb)==3 and adb[:2]==['adb','-s'] and re.fullmatch(r'emulator-\d+',adb[2]),
            'Clock capture requires an isolated hosted emulator')

    def run(*args):
        return shell(*adb,'shell',*args,timeout=8)

    require(run('getprop','ro.boot.qemu.avd_name') == 'Journal_Pixel10_AppScreens' and
            run('getprop','ro.build.version.sdk') == '36' and
            run('am','get-current-user') == '0', 'Wrong AVD or user')
    def setting(verb,*args):
        return run('settings','--user','0',verb,'secure','clock_seconds',*args)
    prior = setting('get')
    require(prior in ('null','0','1'), 'Unexpected SystemUI clock preference')
    state = dict(previous=prior)
    try:
        if prior != '1':
            setting('put','1')
        state['during'] = setting('get')
        require(state['during']=='1', 'SystemUI did not accept clock seconds')
        yield state
    finally:
        if prior == 'null':
            setting('delete')
        elif prior == '0':
            setting('put','0')
        state['restored'] = setting('get')
        require(state['restored']==prior, 'SystemUI clock restoration failed')


def clock_receipt(state):
    require(state['previous'] in ('null','0','1') and state['during']=='1'
            and state['previous']==state['restored'], 'Unverified SystemUI clock state')


def status_changes(raw, times):
    """Witness changes in the seconds glyphs on Pixel 10 at 720x1616 / 400 dpi.

    Count high-contrast changes in the right part of the clock while the
    hour/minute prefix remains fixed. A single minute rollover is insufficient.
    These indices are evidence, not an alternative source of timestamps.
    """
    stride = 104*30
    require(len(raw)==len(times)*stride, 'Clock analysis changed the frame count')
    def region(offset,width):
        return [104*y+x for y in range(30) for x in range(offset,offset+width)]
    left, right = region(0,40), region(64,40)
    candidates = []
    for i,t in enumerate(times):
        frame = raw[i*stride:(i+1)*stride]
        def ink(indices):
            return {k for k in indices if abs(frame[k]-frame[0])>100}
        prefix, suffix = ink(left), ink(right)
        if len(prefix)<30 or len(suffix)<15:
            continue
        best = [i]
        candidates = [v for v in candidates if t-v[0]<=1_500_000_000]
        for old, a, b, chain in candidates:
            if (t-old>=500_000_000 and len(prefix^a)<=12 and len(suffix^b)>=16
                    and len(chain)>=len(best)):
                best = chain+[i]
        if len(best)==3:
            return best
        candidates.append((t,prefix,suffix,best))
    raise ValueError('No visible SystemUI seconds in original launch frames')


def clock_frames(path, times):
    raw = subprocess.check_output(['ffmpeg','-v','error','-xerror','-i',str(path),
        '-vf','crop=104:30:24:32','-fps_mode','passthrough','-enc_time_base','-1',
        '-pix_fmt','gray','-f','rawvideo','-'],timeout=90)
    return status_changes(raw,times)

def elapsed_ns(raw):
    m = re.fullmatch(rb'(\d+)\.(\d\d) \d+\.\d\d\n?', raw)
    require(m and int(m[1]) > 0, 'Invalid Android /proc/uptime')
    return (int(m[1])*100 + int(m[2])) * TICK


def idr_receipt(data):
    offset = 0
    while len(data) >= offset+8:
        n, atom = struct.unpack_from('>I4s', data, offset)
        if atom == b'mdat':
            if len(data) < offset+20:
                return None
            require(offset and n == 1 and data[offset+8:offset+16] == b'????????',
                    'Not a live extended mdat')
            pos = offset+16
            length = struct.unpack_from('>I', data, pos)[0]+4
            require(5 < length <= LIMIT-pos, 'Invalid first AVC sample size')
            packet = data[pos:pos+length]
            if len(packet) != length:
                return None
            require(packet[4] & 0x9f == 5, 'First AVC sample is not an IDR')
            return dict(position=pos, bytes=length, sha256=hashlib.sha256(packet).hexdigest())
        require(atom == (b'free' if offset else b'ftyp') and 8 <= n <= LIMIT-offset,
                'Unexpected live MP4 prefix')
        offset += n


class AndroidLaunch(Chapters):
    def stamp(self):
        before = time.monotonic()-self.wall_zero
        raw = subprocess.check_output([*self.adb, 'exec-out','cat','/proc/uptime'], timeout=3)
        return dict(bootNs=elapsed_ns(raw), before=before, after=time.monotonic()-self.wall_zero)

    def start(self):
        self.adb = ['adb','-s',self.device]
        self.remote = '/data/local/tmp/journal-launch-'+secrets.token_hex(10)+'.mp4'
        stamp = self.stamp()
        self.current = dict(file='chapter-001.mp4', scenes=[], requestClock=stamp,
                            requested=time.monotonic()-self.wall_zero)
        self.process = subprocess.Popen([*self.adb,'shell','screenrecord','--size',
            f'{self.size[0]}x{self.size[1]}','--bit-rate','12000000','--time-limit','180',self.remote],
            stdout=subprocess.DEVNULL)
        end = time.monotonic()+25
        scrolled = False
        while time.monotonic() < end:
            require(self.process.poll() is None, 'Android recorder exited before IDR')
            # Only the isolated Settings foreground. A real list scroll lets the
            # multi-track writer flush its first interleaved chunk before launch.
            raw = subprocess.check_output([*self.adb,'exec-out',
                f'if [ -f {self.remote} ]; then head -c {LIMIT} {self.remote}; fi'], timeout=5)
            proof = idr_receipt(raw)
            if proof:
                self.current.update(firstFrame=READY, idr=proof, started=time.monotonic()-self.wall_zero)
                return
            if not scrolled and b'mdat????????' in raw:
                from motion_review import foreground, SETTINGS
                foreground(self.adb, SETTINGS)
                read(*self.adb,'shell','input','swipe','540','1710','540','710','1800',timeout=8)
                scrolled = True
            time.sleep(.08)
        raise TimeoutError('No complete live AVC IDR before cold launch')

    def mark(self, key):
        item = dict(id=key)
        if key in ('resume','returned'):
            # The caller has already checked focus and PID. Bind both visible
            # states to real frames, not just to a successful lifecycle event.
            image = self.out/(key+'.png')
            image.write_bytes(subprocess.check_output([*self.adb,'exec-out','screencap','-p'], timeout=10))
            item['screenSHA256'] = digest(image)
        stamp = self.stamp()
        self.current['scenes'].append(dict(item, clock=stamp,
            wallOffsetSeconds=round(stamp['after']-self.current['started'],3)))

    def _confirmed_return(self, pid):
        from motion_review import foreground, PACKAGE_ID
        require(self.process is not None and self.process.poll() is None,
                'Android recorder exited before return witness')
        foreground(self.adb, PACKAGE_ID)
        require(read(*self.adb, 'shell', 'pidof', PACKAGE_ID) == str(pid),
                'Recorded Journal process changed')

    def returned(self, pid):
        # Called after the real resume callback, its latency measurement and
        # foreground/PID validation. This is a separate visual checkpoint.
        require(type(pid) is int and pid > 0, 'Missing recorded Journal PID')
        self._return_pid = pid
        self._confirmed_return(pid)
        time.sleep(RETURN_SETTLE_SECONDS)
        self._confirmed_return(pid)
        self.scene('returned')

    def stop(self):
        try:
            if self.process and self.current.get('firstFrame'):
                if self.seen == self.expected:
                    # Wait for genuine native frames before stopping the encoder,
                    # not a synthetic hold or an adjustment to its timestamps.
                    require(hasattr(self,'_return_pid'), 'Missing recorded return witness')
                    self._confirmed_return(self._return_pid)
                    time.sleep(RETURN_TAIL_SECONDS)
                    self._confirmed_return(self._return_pid)
                self.current['stopClock'] = self.stamp()
        finally:
            super().stop()


def coverage(p, timing):
    scenes = p['scenes']
    require([s['id'] for s in scenes] == ['cold','resume','returned'], 'Incomplete launch')
    stamps = [p['requestClock'], *(s['clock'] for s in scenes), p['stopClock']]
    end = boot = 0
    for s in stamps:
        require(end < s['before'] < s['after'] <= s['before']+.5 and
                type(s['bootNs']) is int and s['bootNs'] % TICK == 0 and s['bootNs'] > boot,
                'Unbounded or unordered Android clock sample')
        end, boot = s['after'], s['bootNs']
    first, last = timing['firstElapsedNs'], timing['lastElapsedNs']
    require(stamps[0]['after'] <= p['requested'] < p['started'] < stamps[1]['before'] and
            end <= p['ended'] and stamps[0]['bootNs'] <= first < stamps[1]['bootNs'] and
            first < last <= boot+TICK, 'No device proof of pre-launch video')
    for s in scenes:
        stamp = s['clock']
        wall = s['wallOffsetSeconds']
        require(wall == round(stamp['after']-p['started'],3) and 0 <= wall <= p['durationSeconds']+1.5 and
                stamp['bootNs']+TICK <= last+1500000000 and
                abs((stamp['bootNs']-stamps[1]['bootNs'])/1e9 -
                    (stamp['after']-stamps[1]['after'])) <= 1.5, 'Uncovered launch marker')


def distance(a, b):
    return sum(abs(x-y) for x,y in zip(a,b))/len(a)


def return_tail_frame(times, images, targets, marker):
    """Require a *later original* returned frame, not merely a long movie."""
    separation = distance(*targets)
    require(separation > 4, 'Indistinguishable Settings and return references')
    candidates = [(distance(targets[1], sample), i) for i,(t,sample) in enumerate(zip(times,images))
                  if t > marker+TICK]
    require(candidates and min(candidates)[0] < min(5, separation/3),
            'Missing native frame after returned marker')
    return min(candidates)[1]


def match(times, images, targets, markers):
    separation = distance(*targets)
    require(separation > 4, 'Indistinguishable Settings and return references')
    found = []
    for index, (target, marker) in enumerate(zip(targets, markers)):
        candidates = [(distance(target, sample), i) for i, (t,sample) in enumerate(zip(times,images))
                      if marker-1500000000 <= t <= marker+TICK and
                      (not index or t > markers[0])]
        require(candidates and min(candidates)[0] < min(5, separation/3),
                'Missing visible Settings or return in native launch')
        found.append(min(candidates)[1])
    return found


def thumbnails(path):
    # Analysis only. Original media remains immutable. No frame rate conversion.
    data = subprocess.check_output(['ffmpeg','-v','error','-xerror','-i',str(path),'-vf',
        'scale=72:162:flags=area','-fps_mode','passthrough','-enc_time_base','-1','-pix_fmt','rgb24','-f','rawvideo','-'],
        timeout=90)
    size = 72*162*3
    require(len(data)%size == 0, 'Incomplete analysis frame')
    return [data[i:i+size] for i in range(0,len(data),size)]


def verify_launch(path, part):
    require(part['firstFrame'] == READY, 'Missing live launch proof')
    frames = json.loads(read('ffprobe','-v','error','-select_streams','v:0','-show_frames',
        '-show_entries','frame=pts_time,best_effort_timestamp_time,pkt_pos,pkt_size,key_frame',
        '-of','json',str(path),timeout=90))['frames']
    require(3 <= len(frames) == part['frames'], 'Insufficient Android launch frames')
    first = frames[0]
    pos, length = int(first['pkt_pos']), int(first['pkt_size'])
    require(first['key_frame'] == 1 and 5 < length <= LIMIT-pos, 'Missing original keyframe')
    with path.open('rb') as f:
        f.seek(pos)
        sample = f.read(length)
    require(len(sample) == length and int.from_bytes(sample[:4],'big') == length-4 and
            sample[4] & 0x9f == 5 and part['idr'] ==
            dict(position=pos, bytes=length, sha256=hashlib.sha256(sample).hexdigest()),
            'First packet differs from live IDR')
    times = winscope.verify(path, [float(x['pts_time']) for x in frames])
    require(times == winscope.verify(path, [float(x['best_effort_timestamp_time']) for x in frames]),
            'Decoder and original timing disagree')
    timing = dict(firstElapsedNs=times[0], lastElapsedNs=times[-1])
    coverage(part,timing)
    targets = []
    for scene in part['scenes'][1:]:
        image = path.parent/(scene['id']+'.png')
        require(not image.is_symlink() and digest(image) == scene['screenSHA256'] and
                image.read_bytes()[:24] == b'\x89PNG\r\n\x1a\n\0\0\0\rIHDR'+struct.pack('>II',1080,2424),
                'Missing full Pixel display receipt')
        frame, = thumbnails(image)
        targets.append(frame)
    images = thumbnails(path)
    require(len(images) == len(times), 'Analysis altered frame count')
    return dict(timing, clockFrames=clock_frames(path,times), matchedFrames=match(times,images,targets,
                [s['clock']['bootNs'] for s in part['scenes'][1:]]),
                returnedTailFrame=return_tail_frame(times,images,targets,part['scenes'][-1]['clock']['bootNs']))
