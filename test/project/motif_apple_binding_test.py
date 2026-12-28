"""Actual released case-plan validation plus disposable signing-gate unit tests.

The fake subprocesses below test orchestration/failure handling only. Native
SwiftUI pixels and real codesign are exclusively the required macOS CI step.
"""
from __future__ import annotations

import copy
from contextlib import redirect_stdout
import io
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
APP = Path(os.environ.get('JOURNAL_MOTIF_RELEASE_APP', ROOT)).resolve()
RECIPE = Path(os.environ.get('JOURNAL_MOTIF_RECIPE', ROOT)).resolve()


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


apple = load('motif_apple_binding_under_test', ROOT/'scripts/acceptance/motif_apple.py')
common = load('motif_supplement_planner_under_test', RECIPE/'scripts/acceptance/motif_supplement.py')
cases = load('published_cases_for_apple_binding', APP/'scripts/acceptance/cases_v2.py')


class AppleMotifBindingTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if 'JOURNAL_MOTIF_RELEASE_APP' in os.environ:
            revision = subprocess.check_output(['git', '-C', str(APP), 'rev-parse', 'HEAD'], text=True).strip()
            if revision != apple.SOURCE:
                raise AssertionError('The explicit release source is not exact beta.27')
        cls.original = cases.bundle()
        cls.expanded = copy.deepcopy(cls.original)
        for device in common.DEVICES:
            cls.expanded['plans'][device] = common.plan_device(cls.original['plans'][device], device)[0]

    def validate(self, replacement=None, device='iPhone'):
        return apple.validate_bundle(self.original, self.expanded if replacement is None else replacement, device)

    def invalid(self, mutator, pattern, device='iPhone'):
        replacement = copy.deepcopy(self.expanded)
        mutator(replacement, replacement['plans'][device])
        with self.assertRaisesRegex(ValueError, pattern):
            self.validate(replacement, device)

    def test_exact_published_count_and_independent_missing_identity(self):
        self.assertEqual(self.validate(device='iPhone'), dict(originalCases=761, expandedCases=1277,
            newCases=516, comparableGroups=56,
            newCaseIDsSHA256='c06b29e5715bdf5ae994b836026b2f34cc4ada955181c24b6fb1c01a430833a2'))
        self.assertEqual(self.validate(device='iPad'), dict(originalCases=777, expandedCases=1433,
            newCases=656, comparableGroups=70,
            newCaseIDsSHA256='eb9c1a98107bde0328b7c336ddecd310d0d6349853d5f8ef85f155bb52a5e9ab'))

    def test_changed_fixture_is_rejected(self):
        self.invalid(lambda bundle, rows: bundle['sets']['showcase']['home'].update(personalAllowed=False), 'fixture or geometry')

    def test_missing_and_duplicate_case_are_rejected(self):
        self.invalid(lambda bundle, rows: rows.pop(), 'case count')
        self.invalid(lambda bundle, rows: rows.__setitem__(-1, copy.deepcopy(rows[0])), 'duplicate Apple case')

    def test_original_protected_control_cannot_change(self):
        self.invalid(lambda bundle, rows: next(r for r in rows if r['locked'])['options'].update(motif='09'), 'changed released native case')

    def test_primary_actual_motif_assertion_cannot_be_removed(self):
        self.invalid(lambda bundle, rows: next(r for r in rows if r['id']=='now-medium-dark').pop('expectedMotif'), 'changed released native case')

    def test_missing_artwork_cannot_be_replaced_by_protected_case(self):
        def mutate(bundle, rows):
            target = next(r for r in rows if r['id'].startswith('supp-motif-'))
            target.update(id='supp-motif-now-standby-dark-10', family='standby', locked=True)
        self.invalid(mutate, 'supplemental artwork ID')

    def test_supplement_cannot_lie_about_motif_or_dimensions(self):
        self.invalid(lambda bundle, rows: next(r for r in rows if r['id'].startswith('supp-motif-'))['options'].update(motif='solid'), 'wrong supplemental artwork fixture/options')
        self.invalid(lambda bundle, rows: next(r for r in rows if r['id'].startswith('supp-motif-')).update(width=123), 'wrong supplemental artwork fixture/options')

    def test_native_privacy_can_not_be_changed(self):
        self.invalid(lambda bundle, rows: next(r for r in rows if r['id'].startswith('supp-motif-'))['options'].update(hidePersonal=True), 'wrong supplemental artwork fixture/options')

    def emulate_binding(self, failure=None):
        """Unit test the staging/signing sequence without claiming macOS native execution."""
        with tempfile.TemporaryDirectory() as work:
            work = Path(work)
            app, recipe, runner = [work/n for n in ('app', 'recipe', 'runner')]
            for path in (app, recipe, runner):path.mkdir()
            (app/'scripts/acceptance').mkdir(parents=True)
            (app/'assets/fonts').mkdir(parents=True)
            (app/'scripts/acceptance/Probe.swift').write_bytes(b'exact released probe source')
            (app/'assets/fonts/JournalTimerDigits-Regular.ttf').write_bytes(b'exact countdown font')
            temp = runner/'journal-apple-iPhone';probe = temp/'Probe.app';probe.mkdir(parents=True)
            (temp/'Probe.swift').write_bytes((app/'scripts/acceptance/Probe.swift').read_bytes())
            (temp/'Extension.swift').write_bytes(b'exact generated extension')
            (probe/'JournalTimerDigits-Regular.ttf').write_bytes((app/'assets/fonts/JournalTimerDigits-Regular.ttf').read_bytes())
            (probe/'Probe').write_bytes(b'old signed executable')
            data = probe/'journal-widget-probe.json'
            data.write_text(json.dumps(self.original, ensure_ascii=False,separators=(',',':')))
            original_bytes = data.read_bytes()
            receipt = temp/'motif-bundle-proof.json'
            recipe_sha = '1'*40
            calls=[]
            def run(args, **kw):
                self.assertFalse(receipt.exists(), 'receipt before final signature verification')
                if args[0]=='codesign':
                    if '--verify' in args:
                        calls.append('verify')
                        self.assertIn('--strict', args)
                        self.assertEqual(args[-1], str(probe))
                        if failure=='final-signature' and calls==['verify','bundle','sign','verify']:
                            raise subprocess.CalledProcessError(1,args)
                    else:
                        calls.append('sign')
                        self.assertEqual(args,['codesign','--force','--sign','-',str(probe)])
                        self.assertNotEqual(data.read_bytes(),original_bytes)
                        (probe/'Probe').write_bytes(b'resigned executable')
                else:
                    calls.append('bundle')
                    self.assertEqual(args[2], 'bundle')
                    self.assertEqual(data.read_bytes(),original_bytes)
                    staged=Path(args[-1]);self.assertEqual(staged.name,'journal-widget-probe.json')
                    self.assertEqual(staged.parent.name,'Probe.app')
                    self.assertTrue(staged.is_relative_to(temp));self.assertNotEqual(staged,data)
                    self.assertEqual(staged.read_bytes(),original_bytes)
                    expanded=copy.deepcopy(self.expanded)
                    if failure=='invalid-bundle':expanded['plans']['iPhone'].pop()
                    staged.write_bytes(common.canonical(expanded))
                return subprocess.CompletedProcess(args,0)
            gen=b'not released extension' if failure=='bad-source' else b'exact generated extension'
            with patch.dict(os.environ, {'RUNNER_TEMP':str(runner)}), patch.object(apple,'git_identity') as git, \
                 patch.object(apple.subprocess,'check_output',return_value=gen), patch.object(apple.subprocess,'run',side_effect=run):
                if failure=='final-signature':
                    with self.assertRaises(subprocess.CalledProcessError):apple.bind(app,recipe,'iPhone',recipe_sha,temp)
                    self.assertEqual(calls,['verify','bundle','sign','verify']);self.assertFalse(receipt.exists())
                elif failure in {'invalid-bundle','bad-source'}:
                    with self.assertRaises(ValueError):apple.bind(app,recipe,'iPhone',recipe_sha,temp)
                    self.assertEqual(calls,[] if failure=='bad-source' else ['verify','bundle'])
                    self.assertEqual(data.read_bytes(),original_bytes);self.assertFalse(receipt.exists())
                else:
                    with redirect_stdout(io.StringIO()):
                        proof=apple.bind(app,recipe,'iPhone',recipe_sha,temp)
                    self.assertEqual(calls,['verify','bundle','sign','verify'])
                    self.assertEqual(git.call_count,4)
                    self.assertEqual(proof['bundleSHA256'],apple.digest(data))
                    self.assertEqual(proof['signedProbeSHA256'],apple.digest(probe/'Probe'))
                    self.assertTrue(proof['codesignVerified'])
                    self.assertEqual(proof,apple.read_json(receipt))
                self.assertEqual((app/'scripts/acceptance/Probe.swift').read_bytes(),b'exact released probe source')
                self.assertEqual((app/'assets/fonts/JournalTimerDigits-Regular.ttf').read_bytes(),b'exact countdown font')
                self.assertFalse(list(temp.glob('.motif-resource-*')))

    def test_seal_resource_only_after_exact_delta_and_real_signature_call(self):
        self.emulate_binding()

    def test_invalid_bundle_preserves_original_and_does_not_sign(self):
        self.emulate_binding('invalid-bundle')

    def test_generated_extension_mismatch_fails_before_signature_or_bundle(self):
        self.emulate_binding('bad-source')

    def test_final_signature_failure_never_emits_receipt(self):
        self.emulate_binding('final-signature')


if __name__=='__main__':unittest.main()
