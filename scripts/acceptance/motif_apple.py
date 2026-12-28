#!/usr/bin/env python3
"""Bind supplemental artwork test data to the exact released Apple probe.

No production files or renderer are patched. The original signed probe is built
by the released apple.sh; only its disposable, not-yet-installed JSON resource is
replaced, then re-signed and verified. Existing native scenes remain controls.
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SOURCE = '074e57efe4dab65a1079990cedcba87e7d3ebc8b'
KINDS = ('now', 'schedule', 'tasks', 'grades', 'absences', 'week', 'actions')
THEMES = ('light', 'dark')
MOTIFS = tuple(f'{n:02d}' for n in range(1, 11)) + ('solid',)
FAMILIES = {'iPhone': ('small', 'medium', 'large', 'xlPortrait'),
            'iPad': ('small', 'medium', 'large', 'xlPortrait', 'xlPad')}
COUNTS = {'iPhone': (761, 1277, 516), 'iPad': (777, 1433, 656)}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_json(path):
    def unique(pairs):
        found = {}
        for k, v in pairs:
            require(k not in found, 'duplicate JSON key: ' + k)
            found[k] = v
        return found
    def invalid(value):
        raise ValueError('non-finite JSON value: ' + value)
    return json.loads(Path(path).read_text(encoding='utf-8'), object_pairs_hook=unique, parse_constant=invalid)


def digest(path):
    with Path(path).open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def rows_by_id(rows):
    require(isinstance(rows, list) and all(isinstance(r, dict) and isinstance(r.get('id'), str) for r in rows),
            'invalid actual Apple plan rows')
    result = {r['id']: r for r in rows}
    require(len(result) == len(rows), 'duplicate Apple case ID')
    return result


def validate_bundle(original, replacement, device):
    """Independent exact-delta oracle, separate from the shared planner.

    Confirm each missing combination using the original fixture and its primary
    controls, not the new planner's expected count or a list of requested IDs.
    Existing rows may gain only the independent 01 motif assertion on ordinary
    full-color, non-protected primary images. Every other original field is kept.
    """
    require(device in FAMILIES, 'unexpected Apple device')
    require(isinstance(original, dict) and isinstance(replacement, dict)
            and {k: v for k, v in original.items() if k != 'plans'} ==
            {k: v for k, v in replacement.items() if k != 'plans'},
            'supplement changed native fixture or geometry truth')
    require(isinstance(original.get('plans'), dict) and isinstance(replacement.get('plans'), dict)
            and original['plans'].keys() == replacement['plans'].keys() ==
            {'iPhone', 'iPad', 'pixel_6', 'pixel_tablet'}, 'native device plan inventory changed')
    old = rows_by_id(original['plans'][device])
    new = rows_by_id(replacement['plans'][device])
    old_count, new_count, missing_count = COUNTS[device]
    require(len(old) == old_count and len(new) == new_count and old.keys() <= new.keys(),
            'wrong exact Apple original/supplemented case count')

    # The canonical primary rows are ordinary, public Home widgets. Accessory,
    # StandBy/iPad Lock, tinted, clear and hidePersonal controls are NOT part of
    # the decorative comparison surface. Their original cases remain untouched.
    primaries = {}
    for kind in KINDS:
        for family in FAMILIES[device]:
            for theme in THEMES:
                base_id = f'{kind}-{family}-{theme}'
                require(base_id in old, 'missing released primary ' + base_id)
                base = old[base_id]
                require(base.get('kind') == kind and base.get('family') == family
                        and base.get('case') == 'showcase' and base.get('minute') == 510
                        and base.get('theme') == theme and base.get('textScale') == 'normal'
                        and base.get('mode') == 'full' and base.get('locked') is False
                        and base.get('requiresLayoutAudit') is True
                        and base.get('options', {}).get('color') == theme
                        and base['options'].get('illustration') is True
                        and base['options'].get('hidePersonal') is False
                        and 'motif' not in base['options'], 'non-comparable released primary ' + base_id)
                primaries[base_id] = base

    for case_id, row in old.items():
        expected = copy.deepcopy(row)
        if case_id in primaries:
            expected['expectedMotif'] = '01'
        require(new[case_id] == expected, 'supplement changed released native case ' + case_id)

    new_expected = {}
    for base_id, base in primaries.items():
        kind, family, theme = (base[k] for k in ('kind', 'family', 'theme'))
        # Compare actual planned choices with identical fixture, time, size,
        # mode, theme, scale, privacy, other options and audit contract.
        represented = {'01'}
        for row in old.values():
            if row.get('expectedMotif') not in MOTIFS:
                continue
            motif = row.get('options', {}).get('motif')
            if motif != row['expectedMotif']:
                continue
            canonical = copy.deepcopy(base)
            canonical['id'] = row['id']
            canonical['options']['motif'] = motif
            canonical['expectedMotif'] = motif
            if row == canonical:
                represented.add(motif)
        for motif in MOTIFS:
            if motif in represented:
                continue
            case_id = f'supp-motif-{kind}-{family}-{theme}-{motif}'
            case = copy.deepcopy(base)
            case['id'] = case_id
            case['options']['motif'] = motif
            case['expectedMotif'] = motif
            new_expected[case_id] = case
    require(len(new_expected) == missing_count, 'released Apple missing-artwork count changed')
    require(set(new) - set(old) == new_expected.keys(), 'missing/unexpected/protected supplemental artwork ID')
    for case_id, row in new_expected.items():
        require(new[case_id] == row, 'wrong supplemental artwork fixture/options: ' + case_id)
    return dict(originalCases=old_count, expandedCases=new_count, newCases=missing_count,
                comparableGroups=len(primaries), newCaseIDsSHA256=hashlib.sha256(
                    '\n'.join(sorted(new_expected)).encode('utf-8')).hexdigest())


def git_identity(root, expected):
    require(re.fullmatch(r'[0-9a-f]{40}', expected) is not None, 'full Git revision required')
    actual = subprocess.check_output(['git', '-C', str(root), 'rev-parse', 'HEAD'], text=True, timeout=30).strip()
    require(actual == expected, 'wrong source or recipe revision')
    dirty = subprocess.check_output(['git', '-C', str(root), 'status', '--porcelain', '--untracked-files=no'],
                                    text=True, timeout=30)
    require(not dirty.strip(), 'tracked checkout changed: ' + str(root.name))


def regular(path):
    return path.is_file() and not path.is_symlink()


def bind(app, recipe, device, recipe_revision, temp):
    app, recipe, temp = map(lambda p: Path(p).resolve(strict=True), (app, recipe, temp))
    require(app != recipe and device in FAMILIES, 'separate app/recipe and known Apple device required')
    expected_temp = Path(os.environ['RUNNER_TEMP']).resolve(strict=True)/('journal-apple-' + device)
    require(temp == expected_temp, 'only the exact disposable Apple probe may be modified')
    git_identity(app, SOURCE)
    git_identity(recipe, recipe_revision)
    probe_app = temp/'Probe.app'; original = probe_app/'journal-widget-probe.json'
    receipt = temp/'motif-bundle-proof.json'
    probe_source = temp/'Probe.swift'; extension_source = temp/'Extension.swift'
    font = probe_app/'JournalTimerDigits-Regular.ttf'; binary = probe_app/'Probe'
    require(probe_app.is_dir() and not probe_app.is_symlink() and all(regular(p) for p in
            (original, probe_source, extension_source, font, binary)), 'missing original compiled Apple probe')
    require(not receipt.exists(), 'stale supplemental bundle receipt')
    require(probe_source.read_bytes() == (app/'scripts/acceptance/Probe.swift').read_bytes(),
            'native probe source differs from release')
    require(font.read_bytes() == (app/'assets/fonts/JournalTimerDigits-Regular.ttf').read_bytes(),
            'countdown font differs from release')
    expected_extension = subprocess.check_output([sys.executable, str(app/'scripts/widgets/install.py'), 'swift'],
                                                  cwd=app, timeout=45)
    require(extension_source.read_bytes() == expected_extension, 'generated extension differs from release')
    # The unmodified released apple.sh prepare already signed this app. Verify
    # that initial resource seal before changing only the disposable JSON.
    subprocess.run(['codesign', '--verify', '--strict', str(probe_app)], check=True, timeout=45)
    old = read_json(original); original_sha = digest(original)
    source_shas = dict(nativeProbeSourceSHA256=digest(probe_source),
                       generatedExtensionSourceSHA256=digest(extension_source),
                       countdownFontSHA256=digest(font))
    # The common planner only accepts a pre-existing, exact generated probe
    # resource inside a Probe.app directory. Stage an exact copy, not a source
    # edit; validate the expanded data independently before replacing the
    # signed app's resource with the validated bytes.
    with tempfile.TemporaryDirectory(prefix='.motif-resource-', dir=temp) as stage:
        replacement = Path(stage)/'Probe.app'/'journal-widget-probe.json'
        replacement.parent.mkdir()
        shutil.copyfile(original, replacement)
        subprocess.run([sys.executable, str(recipe/'scripts/acceptance/motif_supplement.py'), 'bundle',
                        '--app', str(app), '--out', str(replacement)], check=True, cwd=recipe, timeout=90)
        require(regular(replacement), 'missing generated supplemental probe bundle')
        checks = validate_bundle(old, read_json(replacement), device)
        bundle_sha = digest(replacement)
        os.replace(replacement, original)
    subprocess.run(['codesign', '--force', '--sign', '-', str(probe_app)], check=True, timeout=45)
    subprocess.run(['codesign', '--verify', '--strict', str(probe_app)], check=True, timeout=45)
    require(digest(original) == bundle_sha and digest(probe_source) == source_shas['nativeProbeSourceSHA256']
            and digest(extension_source) == source_shas['generatedExtensionSourceSHA256']
            and digest(font) == source_shas['countdownFontSHA256'], 'sealed probe resource or source changed')
    git_identity(app, SOURCE)
    git_identity(recipe, recipe_revision)
    # Re-signing updates Mach-O signature metadata, so its final hash is a new
    # receipt, not a byte-equality claim about the prior signature.
    proof = dict(schema='journal-widget-motif-apple-bundle-v1', device=device,
                 sourceRevision=SOURCE, recipeRevision=recipe_revision, **checks, **source_shas,
                 originalBundleSHA256=original_sha, bundleSHA256=bundle_sha,
                 signedProbeSHA256=digest(binary), codesignVerified=True,
                 releaseAppTrackedFilesUnchanged=True)
    staging = receipt.with_suffix('.json.part')
    require(not staging.exists(), 'stale supplemental bundle receipt staging')
    staging.write_text(json.dumps(proof, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')
    os.replace(staging, receipt)
    print(json.dumps(proof, ensure_ascii=False), flush=True)
    return proof


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--app', type=Path, required=True)
    p.add_argument('--recipe', type=Path, required=True)
    p.add_argument('--device', choices=tuple(FAMILIES), required=True)
    p.add_argument('--recipe-revision', required=True)
    p.add_argument('--temp', type=Path, required=True)
    a = p.parse_args()
    bind(a.app, a.recipe, a.device, a.recipe_revision, a.temp)


if __name__ == '__main__':
    main()
