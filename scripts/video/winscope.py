"""Validate the two timing-only MP4 tracks written by Android screenrecord.

FFmpeg versions may list these tracks without emitting data packets. Read the
one sample referenced by each actual MP4 sample table, never scan for magic
bytes in the video. AOSP reference: frameworks/av@297eaacfa6/cmds/screenrecord.
"""
import struct


def require(ok, message):
    if not ok:
        raise ValueError(message)


def boxes(f, start, end):
    while start < end:
        require(end-start >= 8, 'Truncated MP4 box')
        f.seek(start)
        size, kind = struct.unpack('>I4s', f.read(8))
        header = 8
        if size == 1:
            require(end-start >= 16, 'Truncated extended MP4 box')
            size = struct.unpack('>Q', f.read(8))[0]
            header = 16
        elif size == 0:
            size = end-start
        require(header <= size <= end-start, 'Invalid MP4 box bounds')
        yield kind, (start+header, start+size)
        start += size


def children(f, parent, kind):
    return [span for name, span in boxes(f, *parent) if name == kind]


def child(f, parent, kind):
    values = children(f, parent, kind)
    require(len(values) == 1, 'Expected one MP4 '+kind.decode('ascii')+' box')
    return values[0]


def payload(f, span, limit):
    start,end=span
    require(0 <= end-start <= limit, 'Oversized MP4 metadata')
    f.seek(start)
    data=f.read(end-start)
    require(len(data)==end-start, 'Truncated MP4 metadata')
    return data


def timing_sample(f, table, media, max_bytes):
    description=payload(f,child(f,table,b'stsd'),512)
    require(len(description)>=16 and description[:8]==struct.pack('>II',0,1)
            and struct.unpack_from('>I',description,8)[0]==len(description)-8
            and description[12:16]==b'mett'
            and description[16:].startswith(b'application/octet-stream\0'),
            'Unexpected screenrecord metadata sample type')
    sizes=payload(f,child(f,table,b'stsz'),16)
    require(len(sizes) in (12,16) and sizes[:4]==bytes(4), 'Invalid screenrecord sample table')
    _,fixed,count=struct.unpack_from('>III',sizes)
    require(count==1 and ((fixed>0 and len(sizes)==12) or (fixed==0 and len(sizes)==16)),
            'Expected one timing sample')
    length=fixed or struct.unpack_from('>I',sizes,12)[0]
    mapping=payload(f,child(f,table,b'stsc'),20)
    require(mapping==struct.pack('>IIIII',0,1,1,1,1), 'Invalid timing chunk map')
    offsets=[(name,span) for name,span in boxes(f,*table) if name in (b'stco',b'co64')]
    require(len(offsets)==1, 'Missing timing chunk offset')
    name,span=offsets[0]
    offset=payload(f,span,16)
    width=4 if name==b'stco' else 8
    require(len(offset)==8+width and offset[:8]==struct.pack('>II',0,1), 'Invalid timing chunk offset')
    pos=int.from_bytes(offset[8:],'big')
    require(0 < length <= max_bytes and any(a <= pos and pos+length <= b for a,b in media),
            'Timing sample outside media')
    return payload(f,(pos,pos+length),max_bytes)


def verify(path, frames):
    count=len(frames)
    require(2 <= count <= 100000, 'Invalid timing frame count')
    with path.open('rb') as f:
        f.seek(0,2)
        whole=(0,f.tell())
        movie=child(f,whole,b'moov')
        media=children(f,whole,b'mdat')
        tracks=children(f,movie,b'trak')
        require(len(tracks)==3, 'Unexpected MP4 track count')
        timings=[]
        for track in tracks:
            mdia=child(f,track,b'mdia')
            hdlr=payload(f,child(f,mdia,b'hdlr'),256)
            require(len(hdlr)>=24, 'Invalid track handler')
            if hdlr[8:12]==b'vide':
                continue
            require(hdlr[8:12]==b'meta' and hdlr[24:].rstrip(b'\0')==b'MetadHandle',
                    'Unexpected MP4 metadata handler')
            table=child(f,child(f,mdia,b'minf'),b'stbl')
            timings.append(timing_sample(f,table,media,32+8*count))
    require(len(timings)==2, 'Missing Winscope track pair')
    legacy=[x for x in timings if x.startswith(b'#VV1NSC0PET1ME!#')]
    current=[x for x in timings if x.startswith(b'#VV1NSC0PET1ME2#')]
    require(len(legacy)==len(current)==1, 'Invalid Winscope timing signatures')
    a,b=legacy[0],current[0]
    require(len(a)==20+8*count and len(b)==32+8*count and struct.unpack_from('<I',a,16)[0]==count,
            'Invalid Winscope timing count')
    version,epoch_offset,declared=struct.unpack_from('<IqI',b,16)
    require(version==2 and epoch_offset>0 and declared==count, 'Invalid Winscope timing version or count')
    micros=struct.unpack_from('<'+'Q'*count,a,20)
    nanos=struct.unpack_from('<'+'Q'*count,b,32)
    # Both tracks represent the same elapsed clock. Microsecond conversion can
    # round sub-microsecond offsets; relative decoded PTS allow 1 ms mux rounding.
    require(all(x>0 for x in micros) and all(abs(y-x*1000)<=999 for x,y in zip(micros,nanos))
            and all(a<b for a,b in zip(micros,micros[1:]))
            and all(a<b for a,b in zip(nanos,nanos[1:]))
            and all(abs((x-micros[0])/1e6-(y-frames[0]))<=.001 for x,y in zip(micros,frames))
            and all(abs((x-nanos[0])/1e9-(y-frames[0]))<=.001 for x,y in zip(nanos,frames)),
            'Winscope timings do not match native video')
    return nanos
