"""Calibrate real Simulator video pixels before recording any public chapter."""
from pathlib import Path
import hashlib
import json
import signal
import subprocess
import tempfile
import time


def require(ok,message):
    if not ok: raise ValueError(message)


def stream(path):
    data=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_streams',
        '-show_entries','stream=codec_type,codec_name,width,height:stream_side_data=rotation',
        '-of','json',str(path)],text=True,timeout=60))
    streams=data['streams']
    require(len(streams)==1 and streams[0]['codec_type']=='video' and streams[0]['codec_name']=='h264',
            'Unexpected calibration/chapter streams')
    video=streams[0]
    rotations=[int(x['rotation']) for x in video.get('side_data_list',[]) if 'rotation' in x]
    require(len(rotations)<=1 and (not rotations or rotations[0] in (-90,0,90)), 'Unknown video display matrix')
    return (video['width'],video['height']),rotations[0] if rotations else 0


def frame(path,out,raw=True,at=0):
    subprocess.run(['ffmpeg','-hide_banner','-loglevel','error',*(['-noautorotate'] if raw else []),
                    '-i',str(path),'-ss',str(at),'-frames:v','1',str(out)],check=True,timeout=30)


def packet_hash(path):
    # Native H.264 packet payload must survive any container-only metadata edit.
    result=subprocess.check_output(['ffmpeg','-hide_banner','-loglevel','error','-i',str(path),
              '-map','0:v:0','-c','copy','-f','hash','-hash','sha256','-'],timeout=160,text=True).strip()
    require(result.startswith('SHA256=') and len(result)==71,'Missing native packet hash')
    return result.split('=',1)[1]


def sha(path):
    with path.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()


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
        process=subprocess.Popen(['xcrun','simctl','io',udid,'recordVideo','--codec=h264',str(recording)],
                                 stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        try:
            time.sleep(2.5)
            require(process.poll() is None,'Native calibration recorder stopped prematurely')
            process.send_signal(signal.SIGINT)
            require(process.wait(timeout=20) in (0,-signal.SIGINT,130),'Native calibration recorder failed')
        finally:
            if process.poll() is None:process.kill();process.wait(timeout=10)
        raw=folder/'raw.png';frame(recording,raw,at=1)
        video=NativeFrame(target,verify_display_edges=ipad);video.calibrate(raw)
        dimensions,rotation=stream(recording)
        require(dimensions==video.raw_size,'Calibration stream does not match decoded native pixels')
        turn={None:0,Image.Transpose.ROTATE_90:90,Image.Transpose.ROTATE_270:-90}[video.rotation]
        receipt={'rawSize':list(dimensions),'rotationDegrees':turn,'originalMatrix':rotation,
                 'screenshotRawSize':list(witness.raw_size),'calibrationVideoSHA256':sha(recording),
                 'calibrationFrameSHA256':sha(raw)}
        # Also prove correct playback geometry/quadrants with real lossless remux
        # before any public capture. The calibration clip is never uploaded.
        normalize(recording,receipt)
        displayed=folder/'displayed.png';frame(recording,displayed,raw=False,at=1)
        confirmed=NativeFrame(target,verify_display_edges=ipad);confirmed.calibrate(displayed)
        require(confirmed.rotation is None and confirmed.raw_size==target,'Native calibration playback orientation failed')
        return receipt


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
