"""Host parser tests only. A mux header or mock process cannot certify a real launch."""
from pathlib import Path
from unittest.mock import patch, Mock
import tempfile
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

    def test_actual_truncated_launch_times_are_not_rescued(self):
        # Original run 53001234560 candidate, artifact 18345054092. The
        # returned marker followed the last original Winscope frame by 2.326 s.
        stamps = [
            (108490000000,16.181835877,16.257643958),
            (113290000000,21.032948486,21.054356928),
            (129590000000,37.330502396,37.363611673),
            (132300000000,40.044955043,40.067639453),
            (133530000000,41.267762451,41.297201254),
        ]
        stamps = [dict(bootNs=a,before=b,after=c) for a,b,c in stamps]
        part = dict(started=21.032936658,requested=16.257648835,ended=41.297215446,
                    durationSeconds=20.137411,requestClock=stamps[0],stopClock=stamps[-1],
                    scenes=[dict(id=k,clock=c,wallOffsetSeconds=w) for k,c,w in
                            zip(('cold','resume','returned'),stamps[1:4],(.021,16.331,19.035))])
        with self.assertRaisesRegex(ValueError,'Uncovered launch marker'):
            clock.coverage(part,dict(firstElapsedNs=109886056939,lastElapsedNs=129973855939))

    def test_return_tail_requires_a_real_distinct_matching_frame(self):
        # Synthetic rows for the parser only. No native footage is inferred.
        m = 132300000000
        a,b = bytes([110]*20),bytes([140]*20)
        times = [m-50_000_000,m+1_000_000,m+10_000_000,m+900_000_000]
        self.assertEqual(clock.return_tail_frame(times,[b,b,a,b],[a,b],m),3)
        for t,images in [(times[:2],[b,b]),(times,[b,b,a,a]),(times,[a,a,b,a]),(times[:1],[b])]:
            with self.assertRaisesRegex(ValueError,'Missing native frame after returned marker'):
                clock.return_tail_frame(t,images,[a,b],m)

    def test_returned_dwell_is_recording_only_and_pid_bound(self):
        with tempfile.TemporaryDirectory() as d:
            video = clock.AndroidLaunch({'cold','resume','returned'},Path(d),'android','emulator-5554',(720,1616))
            video.adb = ['adb','-s','emulator-5554']
            video.process = Mock()
            video.process.poll.return_value = None
            video.current = {'firstFrame':clock.READY}
            video.seen = {'cold','resume'}
            order = []
            def scene(key):
                order.append(key)
                video.seen.add(key)
                video.stop()
            def focus(*args,**kwargs):
                order.append('focus')
            def pid(*args,**kwargs):
                order.append('pid')
                return '4979'
            def stamp():
                order.append('stamp')
                return {'bootNs':123}
            with patch('motion_review.foreground',side_effect=focus), \
                    patch.object(clock,'read',side_effect=pid), \
                    patch.object(clock.time,'sleep',side_effect=lambda n:order.append(n)), \
                    patch.object(video,'scene',side_effect=scene),patch.object(video,'stamp',side_effect=stamp), \
                    patch.object(clock.Chapters,'stop',side_effect=lambda:order.append('stop')):
                video.returned(4979)
            self.assertEqual(order,['focus','pid',2.0,'focus','pid','returned','focus','pid',6.0,
                                    'focus','pid','stamp','stop'])
            with patch('motion_review.foreground'),patch.object(clock,'read',return_value='3'), \
                    patch.object(video,'scene') as scene,patch.object(clock.time,'sleep') as sleep:
                with self.assertRaisesRegex(ValueError,'Recorded Journal process changed'):
                    video.returned(4979)
                scene.assert_not_called();sleep.assert_not_called()


    def test_incomplete_capture_stops_without_a_return_tail(self):
        with tempfile.TemporaryDirectory() as d:
            video = clock.AndroidLaunch({'cold','resume','returned'},Path(d),'android','emulator-5554',(720,1616))
            video.process=Mock()
            video.seen={'cold','resume'}
            video.current={'firstFrame':clock.READY}
            with patch.object(clock.time,'sleep') as sleep, patch.object(video,'stamp',return_value={'bootNs':123}), \
                    patch.object(clock.Chapters,'stop') as stop:
                video.stop()
            sleep.assert_not_called();stop.assert_called_once()
            self.assertEqual(video.current['stopClock'],{'bootNs':123})


    def test_no_rescue_of_recording_without_settings_or_return(self):
        frames = [i*100000000 for i in range(40)]
        a,b = bytes([110]*20),bytes([140]*20)
        images = [b]*16+[a]*5+[b]*19
        self.assertEqual(clock.match(frames,images,[a,b],[2000000000,3000000000]),[16,21])
        for invalid in ([b]*40, [a]*40, [a]*4+[b]*36, [b]*16+[a]*24):
            with self.assertRaises(ValueError):
                clock.match(frames,invalid,[a,b],[2000000000,3000000000])
