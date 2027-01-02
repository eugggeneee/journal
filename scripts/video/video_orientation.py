"""Calibrate real Simulator video pixels before recording any public chapter."""
from pathlib import Path
import hashlib
import json
import math
import signal
import subprocess
import tempfile
import time


def require(ok,message):
    if not ok: raise ValueError(message)


def regular_nonempty(path):
    return path.is_file() and not path.is_symlink() and path.stat().st_size>0


def stream(path, *, calibration=False):
    entries='stream=codec_type,codec_name,width,height'
    flags=[]
    if calibration:
        require(regular_nonempty(path),f'Missing/empty calibration recording: {path}')
        flags=['-count_frames','-show_format']
        entries+=',nb_read_frames:format=duration'
    data=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_streams',*flags,
        '-show_entries',entries+':stream_side_data=rotation',
        '-of','json',str(path)],text=True,timeout=60))
    streams=data['streams']
    require(len(streams)==1 and streams[0]['codec_type']=='video' and streams[0]['codec_name']=='h264',
            'Unexpected calibration/chapter streams')
    video=streams[0]
    if calibration:
        frames=video.get('nb_read_frames')
        duration=data.get('format',{}).get('duration')
        print(f'Native calibration recording {path.name}: duration={duration!r}s, '
              f'decodedFrames={frames!r}, size={video.get("width")}x{video.get("height")}',flush=True)
        try: seconds=float(duration)
        except (ValueError,TypeError): seconds=0
        require(isinstance(frames,str) and frames.isascii() and frames.isdecimal() and int(frames)>0 and
                math.isfinite(seconds) and seconds>0,f'No valid native calibration sample: {path}')
    rotations=[int(x['rotation']) for x in video.get('side_data_list',[]) if 'rotation' in x]
    require(len(rotations)<=1 and (not rotations or rotations[0] in (-90,0,90)), 'Unknown video display matrix')
    return (video['width'],video['height']),rotations[0] if rotations else 0


def frame(path,out,raw=True):
    # The static calibration probe may produce only one native sample even
    # after 2.5 seconds of host wall time. Seeking to timestamp 1 can exit
    # successfully without creating a PNG. Decode the first real video frame
    # with no seek, before and after the packet-preserving orientation remux.
    # This is solely a private calibration image, never a published chapter.
    require(regular_nonempty(path),f'Missing/empty calibration recording: {path}')
    require(not out.exists() and not out.is_symlink(),f'Duplicate calibration frame output: {out}')
    subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-xerror',*(['-noautorotate'] if raw else []),
                    '-i',str(path),'-map','0:v:0','-frames:v','1',str(out)],check=True,timeout=30)
    require(regular_nonempty(out),f'FFmpeg produced no calibration PNG: {out} from {path}')
    with out.open('rb') as image:
        require(image.read(8)==b'\x89PNG\r\n\x1a\n',f'Invalid calibration PNG: {out}')


def packet_hash(path):
    # Native H.264 packet payload must survive any container-only metadata edit.
    result=subprocess.check_output(['ffmpeg','-hide_banner','-loglevel','error','-i',str(path),
              '-map','0:v:0','-c','copy','-f','hash','-hash','sha256','-'],timeout=160,text=True).strip()
    require(result.startswith('SHA256=') and len(result)==71,'Missing native packet hash')
    return result.split('=',1)[1]


def sha(path):
    with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()


# The orientation fixture stays on screen while the actual recorder starts.
# Give the native encoder/finalizer bounded time independently of its sample.
CALIBRATION_FIRST_FRAME_SECONDS = 30
CALIBRATION_SAMPLE_SECONDS = 2.5
CALIBRATION_FINALIZE_SECONDS = 60


def record_calibration(udid, recording):
    from native import wait_for_first_frame
    command = ['xcrun','simctl','io',udid,'recordVideo','--codec=h264',str(recording)]
    # Keep stderr readable for both the actual first-frame handshake and a
    # native encoder error, never a PIPE that could block a slow recorder.
    with tempfile.TemporaryFile() as log:
        process = subprocess.Popen(command, stdout=subprocess.DEVNULL, stderr=log)
        stage = 'first frame'
        failed = True
        try:
            wait_for_first_frame(process, log, timeout=CALIBRATION_FIRST_FRAME_SECONDS)
            print('Native orientation calibration first frame enqueued.', flush=True)
            stage = 'sample'
            time.sleep(CALIBRATION_SAMPLE_SECONDS)
            require(process.poll() is None,'Native calibration recorder stopped prematurely')
            stage = 'finalize'
            process.send_signal(signal.SIGINT)
            status = process.wait(timeout=CALIBRATION_FINALIZE_SECONDS)
            require(status in (0,-signal.SIGINT,130),f'Native calibration recorder failed: {status}')
            failed = False
        except (ValueError,OSError,subprocess.SubprocessError) as exc:
            print(f'Native orientation calibration ({stage}) failed: {exc!r}', flush=True)
            raise
        finally:
            try:
                # Failed evidence is discarded; reap precisely the recorder
                # we launched, not the Simulator or any unrelated processes.
                if process.poll() is None:
                    process.kill()
                    process.wait(timeout=10)
            finally:
                if failed:
                    end = log.seek(0,2)
                    log.seek(max(0,end-8192))
                    print('Native calibration recorder stderr:\n' +
                          log.read(8192).decode('utf-8',errors='replace'), flush=True)


def calibrate(udid, target, scratch, *, ipad=False):
    from frame_orientation import NativeFrame
    from rotate_device import rotate_device
    from PIL import Image
    witness=NativeFrame(target,verify_display_edges=ipad)
    with tempfile.TemporaryDirectory(dir=scratch,prefix='orientation-') as name:
        folder=Path(name); screenshot=folder/'screen.png'
        witness.capture_probe(screenshot,lambda:subprocess.run(['xcrun','simctl','io',udid,'screenshot',str(screenshot)],
                       check=True,timeout=35),rotate=(lambda:rotate_device(udid)) if ipad else None)
        recording=folder/'calibration.mp4'
        record_calibration(udid,recording)
        stage='probe recording'
        try:
            dimensions,rotation=stream(recording,calibration=True)
            stage='decode raw first frame'
            raw=folder/'raw.png';frame(recording,raw)
            stage='prove raw framebuffer orientation'
            video=NativeFrame(target,verify_display_edges=ipad);video.calibrate(raw)
            require(dimensions==video.raw_size,'Calibration stream does not match decoded native pixels')
            turn={None:0,Image.Transpose.ROTATE_90:90,Image.Transpose.ROTATE_270:-90}[video.rotation]
            receipt={'rawSize':list(dimensions),'rotationDegrees':turn,'originalMatrix':rotation,
                     'screenshotRawSize':list(witness.raw_size),'calibrationVideoSHA256':sha(recording),
                     'calibrationFrameSHA256':sha(raw)}
            # Also prove correct playback geometry/quadrants with real lossless remux
            # before any public capture. The calibration clip is never uploaded.
            stage='lossless packet-preserving remux'
            normalize(recording,receipt)
            stage='decode displayed first frame'
            displayed=folder/'displayed.png';frame(recording,displayed,raw=False)
            stage='prove displayed framebuffer orientation'
            confirmed=NativeFrame(target,verify_display_edges=ipad);confirmed.calibrate(displayed)
            require(confirmed.rotation is None and confirmed.raw_size==target,'Native calibration playback orientation failed')
            return receipt
        except (ValueError,OSError,subprocess.SubprocessError) as exc:
            # The HTTP callback sends only 500 to the fixture. The native job
            # log must identify a failed frame/packet/playback proof itself.
            print(f'Native orientation calibration verification failed ({stage}): {type(exc).__name__}: {exc}', flush=True)
            raise


def normalize(path, receipt):
    raw,original=stream(path); rotation=receipt['rotationDegrees']
    require(list(raw)==receipt['rawSize'] and rotation in (-90,0,90),'Native chapter orientation differs from calibrated recorder')
    before=sha(path); packets=packet_hash(path)
    changed=original!=rotation
    if changed:
        dest=path.with_name(path.stem+'.orientation.mp4')
        require(not dest.exists(),'Duplicate orientation output')
        # FFmpeg's explicit input option sets the MP4 display matrix without
        # re-encoding, interpolation, cropping or rearranging native packets.
        help_text=subprocess.check_output(['ffmpeg','-hide_banner','-h','full'],text=True,stderr=subprocess.STDOUT,timeout=20)
        args=(['-display_rotation',str(rotation),'-i',str(path),'-map','0:v:0','-c','copy']
              if '-display_rotation' in help_text else
              ['-i',str(path),'-map','0:v:0','-c','copy','-metadata:s:v:0',f'rotate={rotation}'])
        subprocess.run(['ffmpeg','-hide_banner','-loglevel','error',*args,str(dest)],check=True,timeout=160)
        require(stream(dest)==(raw,rotation) and packet_hash(dest)==packets,'Lossless orientation proof failed')
        dest.replace(path)
    return {'nativeSHA256':before,'nativePacketSHA256':packets,'containerOrientationChanged':changed,
            'encodedWidth':raw[0],'encodedHeight':raw[1],'rotationDegrees':rotation}
