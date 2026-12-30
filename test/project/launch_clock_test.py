"""Host parser tests only. A mux header or mock process cannot certify a real launch."""
from pathlib import Path
import struct
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts/video'))
import launch_clock as clock


class LaunchClockTest(unittest.TestCase):
    def test_live_writer_requires_complete_length_prefixed_idr(self):
        atom = lambda name: struct.pack('>I4s', 12, name) + bytes(4)
        header = atom(b'ftyp') + atom(b'free') + b'\0\0\0\1mdat????????'
        idr = struct.pack('>I', 12) + b'\x65' + b'\x12'*11
        for n in range(len(header+idr)):
            self.assertIsNone(clock.idr_receipt((header+idr)[:n]))
        proof = clock.idr_receipt(header+idr+b'extra')
        self.assertEqual((proof['position'], proof['bytes']), (40,16))
        for bad in (header.replace(b'free',b'uuid')+idr, header+idr.replace(b'\x65',b'\x41'),
                    header.replace(b'????????',bytes(8))+idr, header+bytes(16)):
            with self.assertRaises(ValueError):
                clock.idr_receipt(bad)

    def test_elapsed_clock_is_quantized_not_host_time(self):
        self.assertEqual(clock.elapsed_ns(b'581.59 25.41\n'), 581590000000)
        for raw in (b'', b'1.1 0.00', b'1.000 0.11', b'err\n9.00 0.00', b'0.00 12.34'):
            with self.assertRaises(ValueError):
                clock.elapsed_ns(raw)

    def test_coverage_must_be_true_on_both_clocks(self):
        def stamp(t, host):
            return dict(bootNs=t*10000000, before=host-.005, after=host)
        events = [dict(id=k, wallOffsetSeconds=t-2, clock=stamp(t*100,t))
                  for k,t in zip(('cold','resume','returned'), (3,6,7))]
        part = dict(started=2, requested=1, ended=8.2, scenes=events, durationSeconds=6,
                    requestClock=stamp(90,.95), stopClock=stamp(810,8.1))
        pair = dict(firstElapsedNs=1200000000, lastElapsedNs=7190000000)
        clock.coverage(part, pair)
        for bad in [dict(firstElapsedNs=3000000000), dict(firstElapsedNs=800000000),
                    dict(lastElapsedNs=5400000000), dict(lastElapsedNs=9100000000)]:
            with self.assertRaises(ValueError):
                clock.coverage(part, pair | bad)
        for bad in [dict(wallOffsetSeconds=8.528), dict(clock=stamp(650,6)),
                    dict(clock=stamp(500,7)), dict(clock=stamp(700,7) | {'before':6.1})]:
            with self.assertRaises(ValueError):
                clock.coverage(part | {'scenes':events[:2]+[events[-1]|bad]}, pair)

    def test_no_rescue_of_recording_without_settings_or_return(self):
        frames = [i*100000000 for i in range(40)]
        a,b = bytes([110]*20),bytes([140]*20)
        images = [b]*16+[a]*5+[b]*19
        self.assertEqual(clock.match(frames,images,[a,b],[2000000000,3000000000]),[16,21])
        for invalid in ([b]*40, [a]*40, [a]*4+[b]*36, [b]*16+[a]*24):
            with self.assertRaises(ValueError):
                clock.match(frames,invalid,[a,b],[2000000000,3000000000])
