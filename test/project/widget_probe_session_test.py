"""Structural regression for the single-session iOS native probe.

Actual rendering/phase completeness is asserted inside Probe.swift and then
verified from the native PNGs, not simulated by these source guards.
"""
from pathlib import Path
import re
import unittest

PROBE=Path(__file__).resolve().parents[2]/'scripts/acceptance/Probe.swift'

class NativeProbeSessionTests(unittest.TestCase):
    def setUp(self):
        self.source=PROBE.read_text()
        self.compact=re.sub(r'\s+','',self.source)

    def test_combined_orders_exact_real_phases_and_runs_once(self):
        self.assertIn('case"--journal-proof=combined":return[.showcase,.full]',self.compact)
        self.assertIn('guardrequests.count==1else{return[]}',self.compact)
        self.assertIn('@Stateprivatevarstarted=false',self.compact)
        self.assertIn('guard!startedelse{return}started=true',self.compact)
        self.assertIn('forphaseinphases{guard!Task.isCancelled,awaitrender(phase)else{return}}',self.compact)
        self.assertIn('appendingPathComponent(phase.rawValue)',self.compact)

    def test_partial_or_stale_phase_cannot_be_committed_as_full(self):
        self.assertIn('stale native probe phase:',self.source)
        self.assertIn('Set(plan.map(\\.id)).count==plan.count',self.compact)
        self.assertIn('Set(results.map(\\.id))==Set(plan.map(\\.id))',self.compact)
        self.assertIn('results.count==plan.count',self.compact)
        self.assertEqual(self.source.count('appendingPathComponent("done.txt")'),1)
        self.assertIn('tryData("ok\\n".utf8).write(to:docs.appendingPathComponent("done.txt"),options:.atomic)returntrue',self.compact)
        self.assertIn('catch{try?Data(String(describing:error).utf8).write(to:docs.appendingPathComponent("failed.txt"),options:.atomic)returnfalse}',self.compact)
        self.assertGreaterEqual(self.source.count('try Task.checkCancellation()'),2)

    def test_only_nil_png_with_all_other_proofs_can_use_one_fresh_attempt(self):
        loop=self.compact.index('attempts:forattemptin1...2{')
        pool=self.compact.index('autoreleasepool{()->NativeCaseOutcomein',loop)
        renderer=self.compact.index('let renderer=ImageRenderer(content:picture)'.replace(' ',''),pool)
        reset=self.compact.index('JournalRegionAudit.shared.reset()',renderer)
        raster=self.compact.index('varpng=image?.pngData()',reset)
        layout=self.compact.index('layoutProof=tryvalidateLayout(',raster)
        rail=self.compact.index('incorrectnativecompactrail',layout)
        retry=self.compact.index('ifpng==nil,attempt==1,actualWidth==c.width,actualHeight==c.height,layoutProof!=nil,errors.isEmpty{return.retryPNG}',rail)
        fail=self.compact.index('ifpng==nil{errors.append("nativePNGserializationfailed',retry)
        accept=self.compact.index('iferrors.isEmpty,letpng,letlayoutProof{',fail)
        decision=self.compact.index('switchoutcome{',accept)
        self.assertLess(loop,pool)
        self.assertLess(pool,renderer)
        self.assertLess(renderer,reset)
        self.assertLess(reset,raster)
        self.assertLess(layout,rail)
        self.assertLess(rail,retry)
        self.assertLess(retry,fail)
        self.assertLess(fail,accept)
        self.assertIn('ifactualWidth!=c.width||actualHeight!=c.height{errors.append',self.compact[raster:layout])
        self.assertIn('case.accepted:breakattempts',self.compact[decision:])
        self.assertIn('case.rejected(letfailure):rejected=failure;breakattempts',self.compact[decision:])
        self.assertIn('tryawaitTask.sleep(nanoseconds:15_000_000_000)',self.compact[decision:])
        self.assertIn('renderAttempts:attempt',self.compact[accept:decision])
        self.assertEqual(self.source.count('return .retryPNG'),1)
        self.assertEqual(self.source.count('ImageRenderer(content:picture)'),1)

    def test_png_recovery_encodes_the_same_capture_and_preserves_every_gate(self):
        capture=self.compact.index('letimage=renderer.uiImage')
        layout=self.compact.index('incorrectnativecompactrail',capture)
        attempt=self.compact.index('ifpng==nil,actualWidth==c.width,actualHeight==c.height,layoutProof!=nil,errors.isEmpty{',layout)
        call=self.compact.index('encodeCapturedPNG(image,pixelWidth:2*c.width,pixelHeight:2*c.height)',attempt)
        retry=self.compact.index('ifpng==nil,attempt==1',call)
        self.assertLess(capture,layout)
        self.assertLess(call,retry)
        encoder=self.compact.split('privatefuncencodeCapturedPNG(',1)[1].split('privateenumNativeCaseOutcome',1)[0]
        self.assertIn('guardletbitmap=image.cgImageelse{return(nil,',encoder)
        self.assertIn('guardimage.imageOrientation==.up,bitmap.width==pixelWidth,bitmap.height==pixelHeight',encoder)
        self.assertIn('CGImageDestinationAddImage(destination,bitmap,nil)',encoder)
        self.assertIn('guardCGImageDestinationFinalize(destination)else',encoder)
        self.assertIn('CGImageSourceGetCount(source)==1',encoder)
        self.assertIn('CGImageSourceCreateImageAtIndex(source,0,nil)',encoder)
        self.assertIn('decoded.width==bitmap.width,decoded.height==bitmap.height',encoder)
        self.assertNotIn('ImageRenderer(',encoder)
        self.assertNotIn('CGContext(',encoder)
        self.assertNotIn('UIGraphics',encoder)
        self.assertIn('pngEncoding:pngEncoding,pngDiagnostic:pngDiagnostic',self.compact)

    def test_only_successful_cases_receive_rows_and_full_failure_is_terminal(self):
        # Actual checks execute on-device; this structural assertion prevents
        # moving a rejected case into the successful receipt or making the
        # first case error terminal before the full matrix has been attempted.
        loop=self.compact.index('for(ix,c)inplan.enumerated()')
        passed=self.compact.index('iferrors.isEmpty,letpng,letlayoutProof{',loop)
        row=self.compact.index('results.append(ResultLine(',passed)
        failed=self.compact.index('appendingPathComponent("failed-cases",isDirectory:true)',row)
        error_json=self.compact.index('failureDir.appendingPathComponent(c.id+".json")',failed)
        capture=self.compact.index('rejectedIDs.append(rejected.id)',error_json)
        early=self.compact.index('ifshowcase{',capture)
        terminal=self.compact.index('if!rejectedIDs.isEmpty{',early)
        done=self.compact.index('appendingPathComponent("done.txt")',terminal)
        self.assertLess(loop,passed)
        self.assertLess(row,failed)
        self.assertLess(failed,error_json)
        self.assertLess(capture,early)
        self.assertLess(early,terminal)
        self.assertLess(terminal,done)
        self.assertEqual(self.source.count('results.append(ResultLine('),1)

if __name__=='__main__':unittest.main()
