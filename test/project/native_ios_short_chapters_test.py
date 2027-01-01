"""Bound the existing iOS portrait native recorder chapter lifetime, not PTS."""
import inspect
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/video'))
import native


class Clock:
    def __init__(self):self.now=0.
    def monotonic(self):return self.now
    def sleep(self,seconds):self.now+=seconds


class LiveProcess:
    def poll(self):return None


class ShortChapterTest(unittest.TestCase):
    def simulated(self,names,platform='ios',size=(1206,2622),short=True):
        clock=Clock()
        with patch.object(native.time,'monotonic',clock.monotonic):
            writer=native.Chapters(set(names),Path('.'),platform,'unit-device',size,wait_ios=platform=='ios')
        if short:writer.shorten_ios_portrait_chapters()
        def start():
            writer.current={'file':f'chapter-{len(writer.parts)+1:03d}.mp4','scenes':[],
                            'started':clock.now-writer.wall_zero}
            writer.process=LiveProcess()
        def stop():
            writer.current['ended']=clock.now-writer.wall_zero
            writer.parts.append(writer.current);writer.current=None;writer.process=None
        # This is only a deterministic callback/control-flow fixture. Existing
        # first-frame process and video verification tests exercise the real
        # startup handshake and strict PTS gates independently.
        writer.start=start;writer.stop=stop
        return clock,writer

    def run_callbacks(self,clock,writer,events):
        with patch.object(native.time,'monotonic',clock.monotonic), \
             patch.object(native.time,'sleep',clock.sleep):
            for stamp,name in events:
                clock.now=stamp
                writer.scene(name)

    def test_short_portrait_rotates_before_new_scene_and_never_omits_or_duplicates(self):
        times=[0.,12.,29.999,30.,44.,59.999,60.,65.]
        names=[f'light/scene-{i}' for i in range(len(times))]
        clock,writer=self.simulated(names)
        self.run_callbacks(clock,writer,list(zip(times,names)))
        self.assertEqual([[s['id'] for s in p['scenes']] for p in writer.parts],
                         [names[:3],names[3:6],names[6:]])
        self.assertEqual(writer.seen,set(names));self.assertIsNone(writer.process)
        self.assertEqual([p['started'] for p in writer.parts],[0.,30.,60.])
        self.assertEqual([p['ended'] for p in writer.parts[:2]],[30.,60.])
        self.assertAlmostEqual(writer.parts[-1]['ended'],66.2)
        self.assertEqual([p['scenes'][0]['wallOffsetSeconds'] for p in writer.parts],[0.,0.,0.])

    def test_late_but_bounded_callback_rotates_and_45_seconds_fails_closed(self):
        names=['light/home','light/schedule']
        clock,writer=self.simulated(names)
        self.run_callbacks(clock,writer,[(0.,names[0]),(44.999,names[1])])
        self.assertEqual([[s['id'] for s in part['scenes']] for part in writer.parts],[[names[0]],[names[1]]])
        self.assertAlmostEqual(writer.parts[0]['ended'],44.999)
        self.assertEqual(writer.seen,set(names))
        clock,writer=self.simulated(names)
        self.run_callbacks(clock,writer,[(0.,names[0])])
        with self.assertRaisesRegex(ValueError,'bounded settled-callback duration'):
            self.run_callbacks(clock,writer,[(45.,names[1])])
        self.assertEqual(writer.seen,{names[0]});self.assertEqual(writer.parts,[])
        writer.abort()
        with self.assertRaisesRegex(ValueError,'Incomplete native recording'):
            writer.finish()

    def test_other_dynamic_profiles_keep_existing_90_second_rule(self):
        names=['dark/home','dark/schedule','dark/grades']
        for platform,size in (('android',(720,1616)),('ios',(2622,1206))):
            with self.subTest(platform=platform):
                clock,writer=self.simulated(names,platform,size,short=False)
                self.assertEqual(writer.dynamic_target_seconds,90)
                self.assertIsNone(writer.dynamic_ceiling_seconds)
                self.run_callbacks(clock,writer,[(0.,names[0]),(44.,names[1]),(90.,names[2])])
                self.assertEqual([[s['id'] for s in part['scenes']] for part in writer.parts],
                                 [names[:2],names[2:]])

    def test_short_scope_is_fresh_iphone_portrait_only_and_capture_entry_is_wired(self):
        for platform,size,plan in (('android',(720,1616),None),('ios',(2622,1206),None),
                                   ('ios',(1206,2622),[['a','b']])):
            with self.subTest(platform=platform,size=size,plan=plan):
                writer=native.Chapters({'a','b'},Path('.'),platform,'unit-device',size,chapter_plan=plan)
                with self.assertRaises(ValueError):writer.shorten_ios_portrait_chapters()
        clock,writer=self.simulated(['light/home','light/schedule'],short=False)
        self.run_callbacks(clock,writer,[(0.,'light/home')])
        with self.assertRaises(ValueError):writer.shorten_ios_portrait_chapters()
        self.assertIn("if platform == 'ios' and selected == 'phone-portrait':\n        writer.shorten_ios_portrait_chapters()",inspect.getsource(native.capture))

    def test_actual_rejected_pair_and_all_strict_limits_still_reject(self):
        # Observed #25 failure at adjacent frame indices 611->612; the strict
        # gate is not bypassed by splitting the *future* native recorder.
        for stamps in ([56.991667,56.991667],[56.991667,55.506667]):
            with self.assertRaisesRegex(ValueError,'Non-monotonic/out-of-range'):
                native.check_timeline(stamps,91.49)
        with self.assertRaisesRegex(ValueError,'excessive timing gap'):
            native.check_timeline([0.,2.001],2.1)


if __name__=='__main__':unittest.main()
