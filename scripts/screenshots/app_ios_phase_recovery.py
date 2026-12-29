"""One-off recovery of the exact beta.27 iOS supplement.

Retain the original Wednesday demo-data fixture, but compile and run each
civil-date phase with its own immutable JOURNAL_CLOCK. The production clock
remains untouched and every before/after native route assertion remains.
Never pretend the recovered fixture is the original one.
"""
from __future__ import annotations

import argparse
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
import uuid

import app_ios_spm_guard as spm

ORIGINAL_RUN = 52365410311
ORIGINAL_RECIPE = '744fd5f66aa8bb8ac52fd06e3415e40f135c90ab'
SOURCE = '074e57efe4dab65a1079990cedcba87e7d3ebc8b'
TAG = 'v1.1.1-beta.27'
PHASES = {'weekday': (0, '2026-11-18T08:10:00Z'),
          'saturday': (3, '2026-11-21T08:10:00Z'),
          'sunday': (4, '2026-11-22T08:10:00Z')}
SCHEMA = 'journal-app-ios-phase-recovery-v1'
PROOF_SCHEMA = SCHEMA + '-native'


def require(ok, message):
    if not ok:
        raise ValueError(message)


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def json_bytes(value):
    return (json.dumps(value, ensure_ascii=False, sort_keys=True, indent=2) + '\n').encode()


def read_json(path):
    def pairs(items):
        result = {}
        for k, v in items:
            require(k not in result, 'Duplicate proof field: ' + k)
            result[k] = v
        return result
    def invalid(value):
        raise ValueError('Non-finite proof number: ' + value)
    return json.loads(path.read_text(encoding='utf-8'), object_pairs_hook=pairs, parse_constant=invalid)


def git_head(root):
    return subprocess.check_output(['git', '-C', str(root), 'rev-parse', 'HEAD'], text=True).strip()


def require_exact(app, recipe):
    require(git_head(app) == SOURCE and git_head(recipe) == ORIGINAL_RECIPE,
            'Wrong released source or original recipe revision')
    subprocess.run(['git', '-C', str(recipe), 'diff', '--exit-code', 'HEAD', '--'], check=True)
    subprocess.run(['git', '-C', str(app), 'diff', '--exit-code', 'HEAD', '--',
                    'lib', 'assets', 'scripts/widgets'], check=True)


def original_imports(recipe):
    """Import the actual immutable recipe, not current main's helpers."""
    sys.path.insert(0, str(recipe.resolve() / 'scripts/screenshots'))
    import app_capture, app_home_supplement, app_supplement_identity
    for module in (app_capture, app_home_supplement, app_supplement_identity):
        require(Path(module.__file__).resolve().is_relative_to(recipe.resolve()),
                'Original helper loaded from wrong recipe')
    return app_capture, app_home_supplement, app_supplement_identity


def phase_ids(all_scenes, phase):
    require(phase in PHASES and len(all_scenes) == len(set(all_scenes)), 'Wrong phase or original scene IDs')
    def which(scene):
        if scene.startswith('home-supplement-saturday-rest-'):
            return 'saturday'
        if scene.startswith('home-supplement-sunday-rest-'):
            return 'sunday'
        return 'weekday'
    result = sorted(s for s in all_scenes if which(s) == phase)
    require(result and (phase == 'weekday' or len(result) == 4), 'Wrong civil-date scene inventory')
    return result


def phase_fixture(original, all_scenes, phase):
    selected = phase_ids(all_scenes, phase)
    offset, _ = PHASES[phase]
    def replace_one(old, new):
        nonlocal original
        require(original.count(old) == 1, 'Unexpected immutable fixture anchor: ' + old[:80])
        original = original.replace(old, new, 1)
    replace_one('const _expected = <String>' + json.dumps(sorted(all_scenes)) + ';',
                'const _expected = <String>' + json.dumps(selected) + ';')
    replace_one('expect(studyDay(journalNow()),day);', f'expect(studyDay(journalNow()),addDays(day,{offset}));')
    replace_one("import 'package:journal/ui/kit/animation/visible_clock.dart';\n", '')
    replace_one('''      if (date!=day) {
        final visible=tester.state(home) as VisibleClock<HomePage>;
        visible.onVisibleClock(minskInstant(date,670),resumed:true);
        await settle();
      }
      checkDate(date);''',
                '''      // A fresh Dart compilation fixes the real journalNow() for this phase.
      // VisibleClock may resample at any time and must report the same date.
      expect(studyDay(journalNow()),date);
      checkDate(date);''')
    replace_one('''      // A settings rebuild may resample the fixed launch clock. The real
      // VisibleClock entry point supplies the correct civil weekend test date.''',
                '''      // A settings rebuild may resample the fixed per-phase launch clock.
      // The actual displayed date must remain correct after the real fold.''')
    replace_one('''        // The unfolded 01..10 current lesson is already authenticated in''',
                '''        if (!_expected.contains(_scheduleId(variant))) continue;
        // The unfolded 01..10 current lesson is already authenticated in''')
    # The original exact before AND after native capture verify() assertions,
    # state/fold/motif checks and final full seen-set assertion are retained.
    return original


def expected_phases(home, app, shard):
    scenes = home.scenes(shard)
    original = home.fixture_text(app, shard)
    result = {}
    union = set()
    for phase, (_, clock) in PHASES.items():
        ids = phase_ids(scenes, phase)
        paths = {f'{mode}/{scene}.png' for mode in ('light', 'dark') for scene in ids}
        require(not union.intersection(paths), 'Overlapping phase paths')
        union.update(paths)
        fixture = phase_fixture(original, scenes, phase)
        result[phase] = dict(clock=clock, fixture=fixture, fixtureSHA256=sha(fixture.encode()), paths=paths)
    require(union == home.required(shard), 'Incomplete native phase partition')
    return result


def binding(shard, run, revision):
    require(type(shard) is int and 0 <= shard < 5 and type(run) is int and run > 0
            and run != ORIGINAL_RUN and re.fullmatch(r'[0-9a-f]{40}', revision) is not None,
            'Invalid actual iOS recovery binding')
    return dict(originalRunId=ORIGINAL_RUN, runId=run, workflowRevision=revision, shard=shard)


def native_proof(native, app, original_id, expected, shard, device):
    lock = subprocess.check_output(['git', '-C', str(app), 'show', 'HEAD:pubspec.lock'])
    require(native.get('tag') == TAG and native.get('sourceSHA') == SOURCE
            and native.get('recipeSHA') == ORIGINAL_RECIPE
            and native.get('method') == 'simctl io after settled app test callback'
            and native.get('model') == device['model'] == 'iPhone 17'
            and native.get('runtime') == 'com.apple.CoreSimulator.SimRuntime.iOS-26-2'
            and native.get('bundleID') == 'eugggeneee.journal'
            and native.get('sourceLockSHA256') == sha(lock)
            and native.get('fixtureSHA256') == expected['fixtureSHA256']
            and native.get('supplementFixtureSha256') == original_id['supplementFixtureSha256']
            and native.get('supplementSceneSetSha256') == original_id['supplementSceneSetSha256']
            and type(native.get('supplementShard')) is int and native['supplementShard'] == shard
            and type(native.get('artworkVariant')) is int and native['artworkVariant'] == 0,
            'Wrong actual phase fixture, native device, source or original scene binding')
    udid = native.get('udid', '')
    require(isinstance(udid, str) and str(uuid.UUID(udid)).lower() == udid.lower(), 'Invalid live native UDID')
    files = native.get('installedSHA256')
    require(isinstance(files, dict) and len(files) >= 3 and 'Info.plist' in files
            and any(k.startswith('Frameworks/App.framework/') for k in files)
            and all(isinstance(v, str) and re.fullmatch(r'[0-9a-f]{64}', v) for v in files.values()),
            'Missing actual installed Flutter executable receipt')


@contextmanager
def temporary_clock(record, app_prepare, clock, scenes):
    old_clock, old_allowed = app_prepare.capture_clock, record.allowed_scenes
    try:
        app_prepare.capture_clock = lambda _app: clock
        record.allowed_scenes = lambda _app, **_kwargs: set(scenes)
        yield
    finally:
        app_prepare.capture_clock, record.allowed_scenes = old_clock, old_allowed


def capture(app, recipe, raw, out, shard, run, revision):
    require_exact(app, recipe)
    c, home, identity = original_imports(recipe)
    import record, app_prepare, ios_capture_supervisor
    require(all(Path(m.__file__).resolve().is_relative_to(recipe.resolve()) for m in (record, app_prepare, ios_capture_supervisor)),
            'Wrong native recorder implementation')
    base = binding(shard, run, revision)
    require(os.environ.get('GITHUB_REF') == 'refs/heads/main'
            and os.environ.get('GITHUB_REPOSITORY') == 'eugggeneee/journal'
            and os.environ.get('GITHUB_SHA') == os.environ.get('GITHUB_WORKFLOW_SHA') == revision
            and os.environ.get('GITHUB_RUN_ID') == str(run)
            and os.environ.get('JOURNAL_APP_SUPPLEMENT_SHARD') == str(shard)
            and os.environ.get('TAG') == TAG and os.environ.get('SOURCE_SHA') == SOURCE
            and os.environ.get('RECIPE_SHA') == ORIGINAL_RECIPE,
            'Wrong actual recovery worker identity')
    expected = expected_phases(home, app, shard)
    fixture = app / 'integration_test/journal_screens_test.dart'
    require(fixture.is_file() and fixture.read_text(encoding='utf-8') == home.fixture_text(app, shard),
            'Original prepared test fixture differs')
    require(not raw.exists() and not out.exists(), 'Recovery must start from empty output')
    raw.mkdir(parents=True)
    assembled = raw / 'assembled'
    assembled.mkdir()
    original_id = identity.proof_fields(app)
    proofs = {}
    spm_state = spm.PinState()
    global_deadline = time.monotonic()+spm.GLOBAL_CAPTURE_BUDGET
    original_receipt = os.environ.get('JOURNAL_APP_DEVICE_RECEIPT')
    try:
        for phase, spec in expected.items():
            work = raw / phase
            work.mkdir()
            images = work / 'images'
            receipt = work / 'installed.json'
            fixture.write_text(spec['fixture'], encoding='utf-8')
            os.environ['JOURNAL_APP_DEVICE_RECEIPT'] = str(receipt.resolve())
            names = {Path(p).stem for p in spec['paths']}
            with (
                temporary_clock(record, app_prepare, spec['clock'], names),
                spm.install_guard(record, ios_capture_supervisor, spm_state, phase, global_deadline),
            ):
                record.capture(app, images)
            require(time.monotonic() < global_deadline, 'Native recovery global budget exhausted')
            package_proof = spm_state.observe(app,complete=True)
            # record.capture returns only after a real Flutter test succeeded and
            # the native session was closed. A failure leaves no sealed artifact.
            require_exact(app, recipe)
            require(fixture.read_text(encoding='utf-8') == spec['fixture'],
                    'Phase fixture changed during native test')
            require(c.walk(images) == spec['paths'] | {'device.json'}, 'Missing/extra phase PNG')
            c.directories(images, spec['paths'] | {'device.json'})
            device = c.verify_device(images, 'portrait')
            proof = read_json(receipt)
            native_proof(proof, app, original_id, spec, shard, device)
            target = assembled / 'device.json'
            if target.exists():
                require(read_json(target) == device, 'Native profile changed between phases')
            else:
                shutil.copyfile(images/'device.json', target)
            for rel in sorted(spec['paths']):
                c.png(images/rel, c.SIZES['portrait'], True)
                dest = assembled / rel
                require(not dest.exists(), 'Repeated native phase path')
                dest.parent.mkdir(exist_ok=True)
                shutil.copyfile(images/rel, dest)
            proofs[phase] = dict(clock=spec['clock'], fixtureSHA256=spec['fixtureSHA256'],
                                 files={rel:c.digest(assembled/rel) for rel in sorted(spec['paths'])},
                                 native=proof,spm=package_proof)
    finally:
        fixture.write_text(home.fixture_text(app, shard), encoding='utf-8')
        if original_receipt is None:
            os.environ.pop('JOURNAL_APP_DEVICE_RECEIPT',None)
        else:
            os.environ['JOURNAL_APP_DEVICE_RECEIPT'] = original_receipt
    require_exact(app, recipe)
    fonts = assembled/'fonts'
    fonts.mkdir()
    for face in ('Black','Bold','Medium'):
        src = Path(os.environ['FLUTTER_ROOT'])/f'bin/cache/artifacts/material_fonts/Roboto-{face}.ttf'
        shutil.copyfile(src, fonts/f'roboto-{face.lower()}.ttf')
    (assembled/'proof.json').write_bytes(json_bytes(dict(schema=PROOF_SCHEMA,recovery=base,
                   originalProof=original_id, phases=proofs)))
    data = contents(assembled, app, recipe, shard, run, revision, decode=True)
    out.mkdir(parents=True)
    for rel in data['files']:
        target = out/rel
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(assembled/rel,target)
    (out/'capture.json').write_bytes(json_bytes(data))
    verify(out, app, recipe, shard, run, revision)
    print(f'Sealed exact native civil-date recovery shard {shard}: {data["sceneCount"]} original scene paths.', flush=True)


def contents(root, app, recipe, shard, run, revision, *, decode):
    c, home, identity = original_imports(recipe)
    expected = expected_phases(home, app, shard)
    base = binding(shard, run, revision)
    original_id = dict(supplementShard=shard,
                       supplementSceneSetSha256=identity.sha(identity.scene_set(shard)),
                       supplementFixtureSha256=home.fixture_sha256(app, shard))
    images = home.required(shard)
    files = images | {'device.json','proof.json'} | c.FONTS
    require(c.walk(root) - {'capture.json'} == files, 'Missing or unexpected native recovery files')
    c.directories(root, files)
    device = c.verify_device(root, 'portrait')
    proof = read_json(root/'proof.json')
    require(set(proof) == {'schema','recovery','originalProof','phases'}
            and proof['schema'] == PROOF_SCHEMA and proof['recovery'] == base
            and proof['originalProof'] == original_id
            and set(proof['phases']) == set(expected), 'Wrong recovered phases or original proof binding')
    hashes = {name:c.digest(root/name) for name in sorted(files)}
    udids = set(); binaries = set(); package_lock = None
    for phase, spec in expected.items():
        found = proof['phases'][phase]
        require(set(found) == {'clock','fixtureSHA256','files','native','spm'}
                and found['clock'] == spec['clock'] and found['fixtureSHA256'] == spec['fixtureSHA256']
                and found['files'] == {rel:hashes[rel] for rel in spec['paths']},
                'Wrong clock, fixture or exact phase PNG bytes')
        native_proof(found['native'], app, original_id, spec, shard, device)
        resolved = spm.validate_receipt(found['spm'])
        require(package_lock is None or package_lock == resolved, 'SwiftPM lock differs between native phases')
        package_lock = resolved
        udid = found['native']['udid'].lower()
        require(udid not in udids, 'Each civil date needs its own native session')
        udids.add(udid)
        executable = tuple(sorted((k,v) for k,v in found['native']['installedSHA256'].items()
                                  if k.startswith('Frameworks/App.framework/')))
        require(executable not in binaries, 'Each civil date needs its own compiled Flutter kernel')
        binaries.add(executable)
    for rel in sorted(images):
        c.png(root/rel,c.SIZES['portrait'],decode)
        if rel.startswith('light/'):
            require(hashes[rel] != hashes['dark/'+rel[6:]], 'Identical light/dark native recovery images')
    return dict(schema=SCHEMA,tag=TAG,source=SOURCE,recipe=ORIGINAL_RECIPE,profile='portrait',
                scope=f'motif-supplement-{shard}',releaseKey=identity.key(ORIGINAL_RECIPE,shard),
                device=device,sceneCount=len(images),files=hashes,supplementProof=original_id,recovery=base)


def verify(root, app, recipe, shard, run, revision):
    require_exact(app, recipe)
    actual = contents(root, app, recipe, shard, run, revision, decode=True)
    require(read_json(root/'capture.json') == actual, 'Native recovery seal mismatch')
    return actual


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('verb',choices=('capture','verify'))
    for arg in ('app','recipe','out'):
        parser.add_argument('--'+arg,type=Path,required=True)
    parser.add_argument('--raw',type=Path)
    parser.add_argument('--shard',type=int,required=True)
    parser.add_argument('--run',type=int,required=True)
    parser.add_argument('--revision',required=True)
    args = parser.parse_args()
    if args.verb == 'capture':
        if args.raw is None:
            parser.error('--raw required for capture')
        capture(args.app.resolve(),args.recipe.resolve(),args.raw.resolve(),args.out.resolve(),args.shard,args.run,args.revision)
    else:
        verify(args.out.resolve(),args.app.resolve(),args.recipe.resolve(),args.shard,args.run,args.revision)


if __name__ == '__main__':
    main()
