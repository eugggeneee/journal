"""Exact beta.27 supplementary native motif cases; never changes production source.

The published release's entire original native plan remains independently
verified. Only the ephemeral probe bundle receives extra cases. Replay calls
the released verifier with the supplemental manifest dependency in memory;
its production/probe sources are unchanged. Only the missing comparisons
are admitted to the supplemental Penpot manifest.
"""
from __future__ import annotations

import argparse
from collections import Counter
from contextlib import contextmanager
from copy import deepcopy
import hashlib
import importlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile

from PIL import Image

SOURCE = '074e57efe4dab65a1079990cedcba87e7d3ebc8b'
DEVICES = ('iPhone', 'iPad', 'pixel_6', 'pixel_tablet')
BASE = dict(zip(DEVICES, (761, 777, 544, 544)))
MISSING = dict(zip(DEVICES, (516, 656, 936, 936)))
FAMILY_COUNTS = dict(zip(DEVICES, (4, 5, 7, 7)))
KINDS = ('now', 'schedule', 'tasks', 'grades', 'absences', 'week', 'actions')
MOTIFS = tuple(f'{n:02d}' for n in range(1, 11)) + ('solid',)
THEMES = ('light', 'dark')
SHA40 = re.compile(r'[0-9a-f]{40}')
SCHEMA = 'journal-widget-motif-supplement-v1'
HERE = Path(__file__).resolve().parent


def require(condition, message):
    if not condition:
        raise ValueError(message)


def canonical(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(',', ':'), allow_nan=False).encode()


def sha_bytes(value):
    return hashlib.sha256(value).hexdigest()


def sha_file(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def unique_pairs(pairs):
    out = {}
    for key, value in pairs:
        require(key not in out, f'Duplicate JSON key {key}')
        out[key] = value
    return out


def read_json(path):
    path = safe_file(path)
    def invalid(value):
        raise ValueError(f'Non-finite JSON value {value}')
    return json.loads(path.read_text(encoding='utf-8'), object_pairs_hook=unique_pairs, parse_constant=invalid)


def safe_file(path):
    path = Path(path)
    require(path.is_file() and not path.is_symlink() and stat.S_ISREG(path.lstat().st_mode),
            f'Unsafe/missing proof file: {path.name}')
    return path


def exact_checkout(path, sha):
    path = Path(path).resolve(strict=True)
    require(SHA40.fullmatch(sha) is not None, 'Expected full source SHA')
    def git(*args):
        return subprocess.check_output(['git', '-C', str(path), *args], text=True).strip()
    require(git('rev-parse', 'HEAD') == sha, 'Wrong exact source/recipe checkout')
    require(not git('status', '--porcelain', '--untracked-files=no'), 'Tracked checkout changed')
    return path


def indexed(rows, context):
    require(isinstance(rows, list), f'Missing {context} rows')
    out = {}
    for row in rows:
        require(isinstance(row, dict) and isinstance(row.get('id'), str) and row['id'] not in out,
                f'Duplicate/malformed {context} identity')
        out[row['id']] = row
    return out


def group_of(case):
    return tuple(case[name] for name in ('kind', 'family', 'theme'))


def plan_device(original, device):
    """Return augmented full plan and exact missing-only comparison ledger."""
    require(device in DEVICES and len(original) == BASE[device], f'Wrong published plan count: {device}')
    plan = deepcopy(original)
    by_id = indexed(plan, 'released plan')
    primary = {group_of(c): c for c in plan
               if c['id'] == f"{c['kind']}-{c['family']}-{c['theme']}" and c['locked'] is False}
    require(len(primary) == len(KINDS) * len(THEMES) * FAMILY_COUNTS[device], 'Wrong eligible public family inventory')
    families = {c['family'] for c in primary.values()}
    require(set(primary) == {(kind, family, theme) for kind in KINDS for family in families for theme in THEMES},
            'Incomplete eligible primary Cartesian inventory')
    groups = {key: {'01': value['id']} for key, value in primary.items()}
    # Native default config canonicalizes to 01. Require that actual rendered
    # motif too in this supplement; the released plan/artifact is untouched.
    for case in primary.values():
        require(case['case'] == 'showcase' and case['textScale'] == 'normal' and case['mode'] == 'full'
                and not case['options'].get('hidePersonal') and case['options'].get('color') == case['theme']
                and 'motif' not in case['options'], 'Unexpected primary fixture')
        case['expectedMotif'] = '01'
    for case in plan:
        key = group_of(case)
        if key not in primary:
            continue
        baseline = primary[key]
        motif = case.get('expectedMotif')
        a, b = case['options'], baseline['options']
        if (case['case'] != baseline['case'] or case['minute'] != baseline['minute']
                or case['textScale'] != 'normal' or case['mode'] != 'full' or case['locked']
                or motif not in MOTIFS or a.get('motif') != motif
                or any(a.get(k) != b.get(k) for k in set(a) | set(b) if k != 'motif')):
            continue
        # Explicit now 01 already has a released bit-identical default control.
        if motif == '01':
            continue
        require(motif not in groups[key], f'Ambiguous comparable motif {key}/{motif}')
        groups[key][motif] = case['id']
    new = []
    for key in sorted(primary):
        base = primary[key]
        for motif in MOTIFS:
            if motif in groups[key]:
                continue
            ident = 'supp-motif-' + '-'.join((*key, motif))
            require(ident not in by_id, f'Duplicate supplemental ID: {ident}')
            case = deepcopy(base)
            case.update(id=ident, expectedMotif=motif)
            case['options']['motif'] = motif
            plan.append(case)
            by_id[ident] = case
            groups[key][motif] = ident
            new.append(ident)
    require(len(new) == MISSING[device] and len(plan) == BASE[device] + MISSING[device],
            f'Wrong missing-only case inventory: {device}')
    require(all(set(choices) == set(MOTIFS) for choices in groups.values()), 'Incomplete choice group')
    return plan, groups, new


@contextmanager
def release_modules(app):
    """Import only exact checked-out release modules; restore interpreter on exit."""
    source = exact_checkout(app, SOURCE)
    folder = source / 'scripts/acceptance'
    names = ('cases_v2', 'verify', 'configure_check')
    old = {name: sys.modules.pop(name, None) for name in names}
    sys.path.insert(0, str(folder))
    try:
        cases = importlib.import_module('cases_v2')
        verifier = importlib.import_module('verify')
        require(Path(cases.__file__).resolve() == folder / 'cases_v2.py' and
                Path(verifier.__file__).resolve() == folder / 'verify.py', 'Wrong released verifier module')
        yield cases, verifier
    finally:
        sys.path.pop(0)
        for name in names:
            sys.modules.pop(name, None)
            if old[name] is not None:
                sys.modules[name] = old[name]


def bundle(app, out):
    """Replace only the original *generated* debug probe JSON, never source."""
    out = safe_file(out)
    with release_modules(app) as (cases, _):
        original = cases.bundle()
        require(read_json(out) == original, 'Generated bundle does not match exact released fixtures')
        planned = deepcopy(original)
        for device in DEVICES:
            planned['plans'][device] = plan_device(original['plans'][device], device)[0]
    require(set(planned) == set(original) and all(planned[k] == original[k] for k in original if k != 'plans'),
            'Production fixture/model changed')
    app = Path(app).resolve(strict=True)
    resolved = out.resolve(strict=True)
    # Only the ephemeral generated Android/Apple bundle is writable. Guard
    # accidental paths and the source checkout's tracked inventory.
    require(resolved.name == 'journal-widget-probe.json', 'Only generated probe bundle may be changed')
    if resolved.is_relative_to(app):
        require(resolved.relative_to(app).parts == ('android','app','src','debug','assets','journal-widget-probe.json'),
                'Refusing to edit a release source file')
        require(subprocess.run(['git', '-C', str(app), 'ls-files', '--error-unmatch', str(resolved.relative_to(app))],
                               capture_output=True).returncode != 0, 'Generated bundle is tracked')
    else:
        require(resolved.parent.name == 'Probe.app', 'Expected generated Apple probe application')
    with tempfile.NamedTemporaryFile(dir=out.parent, prefix='.motif-bundle-', delete=False) as t:
        staged = Path(t.name)
        t.write(canonical(planned))
    staged.replace(out)
    exact_checkout(app, SOURCE)
    return {d: len(planned['plans'][d]) for d in DEVICES}


def copy_evidence(source, destination):
    source = Path(source).resolve(strict=True)
    require(source.is_dir(), 'Missing native proof directory')
    destination.mkdir()
    for directory, dirs, names in os.walk(source, followlinks=False):
        directory = Path(directory)
        target = destination / directory.relative_to(source)
        for d in dirs:
            item = directory / d
            require(not item.is_symlink() and item.is_dir() and '\\' not in d, 'Unsafe native proof directory')
            (target / d).mkdir()
        for n in names:
            item = safe_file(directory / n)
            require('\\' not in n, 'Unsafe native proof file')
            if directory == source and n in ('manifest.json','supplement-manifest.json'):
                continue
            try:
                os.link(item, target / n)
            except OSError:
                shutil.copyfile(item, target / n)


def comparison_rows(folder, full, plan, groups, missing):
    captured = indexed(full['captures'], 'verified capture')
    raw = indexed(read_json(folder / 'rows.json'), 'raw native')
    cases = indexed(plan, 'supplemental plan')
    require(set(raw) == set(captured) == set(cases), 'Supplemental native case set mismatch')
    proof_groups = []
    rows = []
    for key, choices in sorted(groups.items()):
        proof = []
        for motif, ident in sorted(choices.items()):
            case, checked, observed = cases[ident], captured[ident], raw[ident]
            require(case['expectedMotif'] == motif == checked.get('expectedMotif') == observed.get('actualMotif'),
                    f'Wrong actual native motif: {ident}')
            require(group_of(case) == key and checked['settings'] == case['options'], 'Misbound comparison options')
            png = safe_file(folder / (ident + '.png'))
            require(sha_file(png) == checked['sha256'], f'Native PNG digest changed: {ident}')
            with Image.open(png) as im:
                im.load()
                require(im.format == 'PNG' and list(im.size) == checked['pixels'], 'Native PNG extent mismatch')
                rgba = sha_bytes(im.convert('RGBA').tobytes())
            proof.append(dict(motif=motif, id=ident, rgbaSha256=rgba, pngSha256=checked['sha256']))
            if ident in missing:
                rows.append(dict(id=ident, kind=key[0], family=key[1], theme=key[2],
                                 actualMotif=motif, width=checked['pixels'][0], height=checked['pixels'][1],
                                 path=ident+'.png', sha256=checked['sha256'], rgbaSha256=rgba,
                                 fixture=case['case'], settings=case['options'], renderMode=case['mode'],
                                 textScale=case['textScale'], locked=case['locked'], minute=case['minute'],
                                 renderer=checked['renderer'], sourceRevision=SOURCE))
        require(len(proof) == len(MOTIFS) and len({p['rgbaSha256'] for p in proof}) == len(MOTIFS),
                f'Duplicate native RGBA motif design: {key}')
        proof_groups.append(dict(kind=key[0], family=key[1], theme=key[2], choices=proof))
    require({r['id'] for r in rows} == set(missing) and len(rows) == len(missing), 'Missing/duplicate new capture')
    return rows, proof_groups


def build_proof(folder, device, recipe, cases, missing, groups):
    proof_path=folder/'motif-bundle-proof.json'
    proof=read_json(proof_path)
    original=cases.bundle()
    generated=deepcopy(original)
    for d in DEVICES:
        generated['plans'][d]=plan_device(original['plans'][d],d)[0]
    apple=device in ('iPhone','iPad')
    expected=dict(schema='journal-widget-motif-'+('apple' if apple else 'android')+'-bundle-v1',
                  device=device,sourceRevision=SOURCE,recipeRevision=recipe,
                  originalCases=BASE[device],expandedCases=BASE[device]+MISSING[device],newCases=MISSING[device],
                  bundleSHA256=sha_bytes(canonical(generated)),releaseAppTrackedFilesUnchanged=True,
                  nativeProbeSourceSHA256=sha_file(Path(cases.__file__).parent/('Probe.swift' if apple else 'Probe.java')))
    if apple:
        root=Path(cases.__file__).resolve().parents[2]
        compiled=subprocess.check_output([sys.executable,str(root/'scripts/widgets/install.py'),'swift'],cwd=root)
        expected.update(codesignVerified=True,comparableGroups=len(groups),
                        originalBundleSHA256=sha_bytes(json.dumps(original,ensure_ascii=False,separators=(',',':')).encode()),
                        newCaseIDsSHA256=sha_bytes('\n'.join(sorted(missing)).encode()),
                        generatedExtensionSourceSHA256=sha_bytes(compiled),
                        countdownFontSHA256=sha_file(root/'assets/fonts/JournalTimerDigits-Regular.ttf'))
    require(all(type(proof.get(k)) is type(v) and proof[k]==v for k,v in expected.items()),'Exact signed/generated native probe receipt mismatch')
    binary='signedProbeSHA256' if apple else 'apkSHA256'
    require(isinstance(proof.get(binary),str) and re.fullmatch(r'[0-9a-f]{64}',proof[binary]) is not None,'Missing actual native build digest')
    result=dict(receiptSha256=sha_file(proof_path),**proof)
    if apple:
        showcase_path=folder/'showcase-manifest.json';showcase=read_json(showcase_path)
        require(showcase.get('sha')==SOURCE and showcase.get('captureType')=='SwiftUI-ImageRenderer' and
                showcase.get('verifiedScope')=='seven-medium-showcase-only' and showcase.get('fullMatrixVerified') is False and
                set(indexed(showcase.get('captures'),'seven native showcase'))=={k+'-medium-dark' for k in KINDS},'Missing independently verified seven medium native controls')
        result['showcaseManifestSha256']=sha_file(showcase_path)
    return result


def _seal(folder, device, recipe, verifier, cases):
    original = cases.manifest(device)
    plan, groups, missing = plan_device(original, device)
    # Do not change the release verifier's algorithm or source file. Inject
    # the explicit reviewed test-only plan, full original controls included.
    released_manifest = verifier.manifest
    try:
        verifier.manifest = lambda d: plan_device(released_manifest(d), d)[0]
        require(verifier.verify(folder, SOURCE) == len(plan), 'Incomplete released native verification')
    finally:
        verifier.manifest = released_manifest
    full = read_json(folder / 'manifest.json')
    require(full['sha'] == SOURCE and len(full['captures']) == len(plan), 'Wrong exact native output')
    rows, proofs = comparison_rows(folder, full, plan, groups, missing)
    binding=build_proof(folder,device,recipe,cases,missing,groups)
    supplement = dict(schema=SCHEMA, tag='v1.1.1-beta.27', sourceRevision=SOURCE,
                      recipeRevision=recipe, recipeSha256=sha_file(Path(__file__)), device=device,
                      originalCaseCount=len(original), fullCaseCount=len(plan), newCaseCount=len(missing),
                      planSha256=sha_bytes(canonical(plan)), fullManifestSha256=sha_file(folder / 'manifest.json'),
                      rawRowsSha256=sha_file(folder / 'rows.json'), notTestedHere=full['notTestedHere'],
                      buildProof=binding,comparisonGroups=proofs, newCaptures=rows)
    return full, supplement


def replay(app, root, device, recipe, *, write=False, strict_recipe=True):
    require(device in DEVICES, 'Wrong native device')
    if strict_recipe:
        exact_checkout(HERE.parents[1], recipe)
    require(SHA40.fullmatch(recipe) is not None, 'Missing recipe revision')
    root = Path(root).resolve(strict=True)
    folder = root / device
    require(folder.is_dir() and not folder.is_symlink(), 'Missing exact native device folder')
    manifest_path, supplement_path = folder / 'manifest.json', folder / 'supplement-manifest.json'
    if write:
        require(not manifest_path.exists() and not supplement_path.exists(), 'Refusing to overwrite proof')
    else:
        safe_file(manifest_path); safe_file(supplement_path)
    with release_modules(app) as (cases, verifier), tempfile.TemporaryDirectory(prefix='motif-proof-') as tmp:
        staged = Path(tmp) / device
        copy_evidence(folder, staged)
        full, supplement = _seal(staged, device, recipe, verifier, cases)
        if write:
            # Keep the native released verifier's exact manifest bytes.
            with manifest_path.open('xb') as f:
                f.write((staged / 'manifest.json').read_bytes())
            with supplement_path.open('xb') as f:
                f.write(canonical(supplement) + b'\n')
        else:
            require(manifest_path.read_bytes() == (staged / 'manifest.json').read_bytes() and
                    read_json(supplement_path) == supplement, 'Native supplement proof changed during independent replay')
    exact_checkout(app, SOURCE)
    return supplement


def main():
    p = argparse.ArgumentParser(description=__doc__)
    commands = p.add_subparsers(dest='operation', required=True)
    b = commands.add_parser('bundle'); b.add_argument('--app', type=Path, required=True); b.add_argument('--out', type=Path, required=True)
    for verb in ('verify','replay'):
        v = commands.add_parser(verb); v.add_argument('--app', type=Path, required=True); v.add_argument('--root', type=Path, required=True)
        v.add_argument('--device', choices=DEVICES, required=True); v.add_argument('--recipe', required=True)
    a = p.parse_args()
    if a.operation == 'bundle':
        print(json.dumps(bundle(a.app, a.out)))
    else:
        result = replay(a.app, a.root, a.device, a.recipe, write=a.operation == 'verify')
        print(json.dumps({k:result[k] for k in ('device','fullCaseCount','newCaseCount','fullManifestSha256')}))

if __name__ == '__main__':
    main()
