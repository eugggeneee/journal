"""Synthetic table fixtures exercise the verifier, not native evidence."""
import struct
import tempfile
import unittest
from pathlib import Path
import sys

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/video'))
import winscope


def box(name,data):
    return struct.pack('>I4s',8+len(data),name)+data


def fixture(legacy,current):
    def track(data,pos,wide):
        sample=box(b'mett',b'application/octet-stream\0'+bytes(8))
        desc=box(b'stsd',struct.pack('>II',0,1)+sample)
        size=box(b'stsz',struct.pack('>IIII',0,0,1,len(data)))
        mapping=box(b'stsc',struct.pack('>IIIII',0,1,1,1,1))
        offsets=box(b'co64' if wide else b'stco',struct.pack('>II',0,1)+pos.to_bytes(8 if wide else 4,'big'))
        return box(b'trak',box(b'mdia',box(b'hdlr',bytes(8)+b'meta'+bytes(12)+b'MetadHandle\0')+
                   box(b'minf',box(b'stbl',desc+size+mapping+offsets))))
    movie=box(b'mdat',legacy+current)
    video=box(b'trak',box(b'mdia',box(b'hdlr',bytes(8)+b'vide'+bytes(12))))
    return movie+box(b'moov',video+track(legacy,8,False)+track(current,8+len(legacy),True))


class WinscopeTest(unittest.TestCase):
    def test_strict_pair_and_actual_relative_timing(self):
        a=b'#VV1NSC0PET1ME!#'+struct.pack('<IQQQ',3,1000000,1033333,1066666)
        b=b'#VV1NSC0PET1ME2#'+struct.pack('<IqIQQQ',2,1700000000000000000,3,1000000123,1033333123,1066666123)
        frames=[0,.033333,.066666]
        with tempfile.TemporaryDirectory() as d:
            path=Path(d)/'unit.mp4'
            path.write_bytes(fixture(a,b))
            winscope.verify(path,frames)
            with self.assertRaisesRegex(ValueError,'timings'):
                winscope.verify(path,[0,.033333,.07])
            for broken in (fixture(a,a),fixture(a,b[:-1]),fixture(a,b[:32]+bytes(24)),
                           fixture(a,b).replace(b'MetadHandle',b'OtherHandle'),
                           fixture(a,b).replace(b'application/octet-stream',b'application/other-stream'),
                           fixture(a,b)[:-1]):
                path.write_bytes(broken)
                with self.assertRaises(ValueError):
                    winscope.verify(path,frames)
