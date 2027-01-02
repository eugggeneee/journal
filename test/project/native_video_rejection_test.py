"""Rejected timing never becomes a valid video; preserve exact diagnostic bytes."""
import contextlib
import hashlib
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/video'))
import native
import timeline_rejection as rejected


def ffprobe(raw, decoded, duration=2.0):
    # Synthetic timestamp fixture only; not a native recording or video output.
    data={'streams':[{'codec_type':'video','codec_name':'h264','width':1206,'height':2622}],
          'format':{'duration':str(duration)},
          'frames':[{'pts_time':str(a),'best_effort_timestamp_time':str(b)} for a,b in zip(raw,decoded)]}
    # Preserve the exact stdout whitespace too, not a reconstruction.
    return (json.dumps(data,indent=2)+'\n\n').encode()


class NativeRejectionTest(unittest.TestCase):
    def fixture(self,root):
        output=root/'video';output.mkdir();path=output/'chapter-001.mp4'
        path.write_bytes(b'unit test only, original byte-transfer fixture, not a native MP4\x00\xff')
        identity={'schema':'journal-native-video-v1','platform':'ios','profile':'phone-portrait',
                  'theme':'dark','channel':'beta','runner':'macos-15','release_id':1,
                  'tag':'v1.1.1-beta.28','sha':'a'*40,'recipe':'b'*40,'assets':{
                      'Journal-v1.1.1-beta.28-android.apk':'sha256:'+'1'*64,
                      'Journal-v1.1.1-beta.28-ios.ipa':'sha256:'+'2'*64}}
        identity['key']=hashlib.sha256(json.dumps(identity,sort_keys=True).encode()).hexdigest()
        chapter={'file':path.name,'requested':1.,'started':4.5,'ended':6.5,
                 'firstFrame':'simctl: Recording started',
                 'scenes':[{'id':'dark/home-default','wallOffsetSeconds':.1}]}
        context={'directory':root/'video-rejected','identity':identity,'run':'53197338078',
                 'attempt':'1','chapter':chapter}
        return path,context

    def reject(self,raw,decoded,series,*,duration=2.0):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder);path,context=self.fixture(root);original=path.read_bytes()
            probe_bytes=ffprobe(raw,decoded,duration)
            with patch.object(native.subprocess,'check_output',return_value=probe_bytes) as command, \
                 patch.object(native.subprocess,'run') as decoder, contextlib.redirect_stdout(io.StringIO()) as logs, \
                 self.assertRaisesRegex(ValueError,'Non-monotonic/out-of-range frame timestamps'):
                native.probe(path,(1206,2622),platform='ios',rejection=context)
            command.assert_called_once(); self.assertEqual(command.call_args.args[0][0],'ffprobe')
            decoder.assert_not_called()  # No FFmpeg decode/re-encode is used to hide a failure.
            output=context['directory'];self.assertEqual({p.name for p in output.iterdir()},
                {'chapter-001.native-rejected.mp4','ffprobe.json','diagnostic.json'})
            self.assertEqual((output/'chapter-001.native-rejected.mp4').read_bytes(),original)
            self.assertEqual((output/'ffprobe.json').read_bytes(),probe_bytes)
            self.assertEqual(path.read_bytes(),original)
            self.assertFalse((path.parent/'manifest.json').exists())
            receipt=json.loads((output/'diagnostic.json').read_bytes())
            self.assertEqual(receipt['status'],'unverified-rejected'); self.assertEqual(receipt['identity'],context['identity'])
            self.assertEqual(receipt['chapter'],context['chapter']); self.assertEqual(receipt['timeline']['failedSeries'],series)
            self.assertEqual(receipt['original']['sha256'],hashlib.sha256(original).hexdigest())
            self.assertEqual(receipt['ffprobe']['sha256'],hashlib.sha256(probe_bytes).hexdigest())
            self.assertIn(series,logs.getvalue())
            return receipt['timeline']

    def test_raw_duplicate_is_not_hidden_by_monotonic_decoded_timestamps(self):
        report=self.reject([0.,.1,.1,.4],[0.,.1,.2,.4],'raw pts_time')
        pair=report['rawPTS']['firstNonIncreasingPair']
        self.assertEqual((pair['previousIndex'],pair['index'],pair['deltaSeconds']),(1,2,0.))
        self.assertIsNone(report['decodedPTS']['firstNonIncreasingPair'])

    def test_decoded_backwards_is_not_hidden_by_monotonic_raw_timestamps(self):
        report=self.reject([0.,.1,.2,.4],[0.,.2,.1,.4],'decoded best_effort_timestamp_time')
        pair=report['decodedPTS']['firstNonIncreasingPair']
        self.assertEqual((pair['previousIndex'],pair['index']),(1,2))
        self.assertLess(pair['deltaSeconds'],0.)
        self.assertIsNone(report['rawPTS']['firstNonIncreasingPair'])

    def test_first_and_last_out_of_range_report_actual_indices(self):
        early=self.reject([-.011,.1,.2],[0.,.1,.2],'raw pts_time')
        self.assertEqual(early['rawPTS']['firstTooEarlyIndex'],0)
        late=self.reject([0.,.1,.2],[0.,.1,2.101],'decoded best_effort_timestamp_time')
        self.assertEqual(late['decodedPTS']['lastOutsideDurationIndex'],2)

    def test_excessive_gap_and_non_finite_diagnostics_keep_strict_gate(self):
        for raw,decoded,expected in (([0.,2.001],[0.,2.001],'excessive timing gap'),
                                     ([0.,float('nan')],[0.,.1],'No usable video frames')):
            with self.subTest(raw=raw), tempfile.TemporaryDirectory() as folder:
                path,context=self.fixture(Path(folder))
                with patch.object(native.subprocess,'check_output',return_value=ffprobe(raw,decoded,3.0)), \
                     contextlib.redirect_stdout(io.StringIO()), self.assertRaisesRegex(ValueError,expected):
                    native.probe(path,(1206,2622),platform='ios',rejection=context)
                report=json.loads((context['directory']/'diagnostic.json').read_bytes())['timeline']['rawPTS']
                if 'gap' in expected:
                    self.assertEqual(report['firstExcessiveGapPair']['index'],1)
                else:
                    self.assertEqual(report['nonFiniteIndices'],[1])

    def test_success_and_geometry_failure_do_not_create_rejected_artifact(self):
        with tempfile.TemporaryDirectory() as folder:
            path,context=self.fixture(Path(folder))
            with patch.object(native.subprocess,'check_output',return_value=ffprobe([0.,.1],[0.,.1],.2)), \
                 patch.object(native.subprocess,'run',return_value=subprocess.CompletedProcess([],0,stderr='')) as decoder:
                result=native.probe(path,(1206,2622),platform='ios',rejection=context)
            decoder.assert_called_once();self.assertEqual(result['frames'],2)
            self.assertFalse(context['directory'].exists())
            with patch.object(native.subprocess,'check_output',return_value=ffprobe([0.,.1],[0.,.1],.2)), \
                 self.assertRaisesRegex(ValueError,'Wrong video encoding'):
                native.probe(path,(1,1),platform='ios',rejection=context)
            self.assertFalse(context['directory'].exists())

    def test_rejection_output_cannot_overwrite_and_failed_write_never_accepts(self):
        with tempfile.TemporaryDirectory() as folder:
            path,context=self.fixture(Path(folder)); context['directory'].mkdir()
            sentinel=context['directory']/'existing';sentinel.write_text('leave intact')
            with patch.object(native.subprocess,'check_output',return_value=ffprobe([0.,0.],[0.,.1])), \
                 contextlib.redirect_stdout(io.StringIO()) as logs, \
                 self.assertRaisesRegex(ValueError,'Non-monotonic/out-of-range frame timestamps'):
                native.probe(path,(1206,2622),platform='ios',rejection=context)
            self.assertEqual(sentinel.read_text(),'leave intact')
            self.assertEqual(list(context['directory'].iterdir()),[sentinel])
            self.assertIn('Could not retain rejected native evidence',logs.getvalue())
            self.assertFalse((path.parent/'manifest.json').exists())

    def test_tampered_copy_is_never_retained_or_accepted(self):
        with tempfile.TemporaryDirectory() as folder:
            path,context=self.fixture(Path(folder))
            original=path.read_bytes()
            def corrupt(source,dest):
                dest.write_bytes(b'changed original bytes')
            with patch.object(native.subprocess,'check_output',return_value=ffprobe([0.,0.],[0.,.1])), \
                 patch.object(rejected.shutil,'copyfile',side_effect=corrupt), \
                 contextlib.redirect_stdout(io.StringIO()) as logs, \
                 self.assertRaisesRegex(ValueError,'Non-monotonic/out-of-range frame timestamps'):
                native.probe(path,(1206,2622),platform='ios',rejection=context)
            self.assertEqual(path.read_bytes(),original)
            self.assertFalse(context['directory'].exists())
            self.assertEqual(list(path.parent.parent.glob('native-rejected-*')),[])
            self.assertIn('Rejected native byte readback mismatch',logs.getvalue())

    def test_non_diagnostic_probe_retains_exact_previous_timing_path(self):
        with tempfile.TemporaryDirectory() as folder:
            path,context=self.fixture(Path(folder))
            probe_bytes=ffprobe([0.,0.],[0.,.1])
            with patch.object(native,'read',return_value=probe_bytes.decode()) as read, \
                 patch.object(native.subprocess,'check_output') as extra, \
                 self.assertRaisesRegex(ValueError,'Non-monotonic/out-of-range frame timestamps'):
                native.probe(path,(1206,2622),platform='ios')
            read.assert_called_once();extra.assert_not_called()
            self.assertFalse(context['directory'].exists())

    def test_no_diagnostic_admission_for_nonportrait_or_linked_source(self):
        with tempfile.TemporaryDirectory() as folder:
            path,context=self.fixture(Path(folder));context['identity']['profile']='phone-landscape'
            with self.assertRaises(ValueError):rejected.retain(path,b'{}',{},'rejected',context)
            self.assertFalse(context['directory'].exists())
            context['identity']['profile']='phone-portrait'
            actual=path.with_name('raw.mp4');path.rename(actual);path.symlink_to(actual)
            with self.assertRaises(ValueError):rejected.retain(path,b'{}',{},'rejected',context)
            self.assertFalse(context['directory'].exists())

    def test_workflow_diagnostic_is_separate_failure_only_and_never_accepted_or_reused(self):
        workflow=(ROOT/'.github/workflows/native-video.yml').read_text()
        entry=workflow.split('      - name: Сохранить только отклонённую',1)[1].split('\n  readback:',1)[0]
        self.assertIn("if: failure() && !cancelled() && inputs.platform == 'ios' && inputs.profile == 'phone-portrait'",entry)
        self.assertIn('name: journal-video-rejected-diagnostic-',entry)
        self.assertIn('path: ${{ runner.temp }}/video-rejected/',entry)
        self.assertIn('retention-days: 1',entry)
        self.assertNotIn('id: upload',entry)
        self.assertIn('artifact_id: ${{ steps.upload.outputs.artifact-id }}',workflow)
        self.assertIn("needs.record.result == 'success'",workflow)
        failed={'id':73,'status':'completed','conclusion':'failure','event':'workflow_dispatch',
                'path':'.github/workflows/native-video.yml','head_sha':'b'*40,'run_attempt':1}
        identity={'recipe':'b'*40,'platform':'ios','profile':'phone-portrait','theme':'dark','key':'c'*64}
        with self.assertRaises(ValueError):native.reusable(identity,'73',lambda _:failed)
        failed['conclusion']='success'
        def get(route):
            if route=='actions/runs/73':return failed
            return {'total_count':1,'artifacts':[{'id':42,'name':'journal-video-rejected-diagnostic-'+'c'*64+'-a1',
                                                  'expired':False,'digest':'sha256:'+'1'*64}]}
        with self.assertRaises(ValueError):native.reusable(identity,'73',get)


if __name__=='__main__':unittest.main()
