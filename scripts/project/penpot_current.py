"""Build an independently verified atlas from the published app’s six native profiles."""
from __future__ import annotations

import argparse
from collections import Counter
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

import penpot_current_builder as builder
import penpot_current_gate as gate
from penpot_records import add_record, digest, git_head, uid
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "screenshots"))
from app_release import identify, recipe_digest, release_key, api
from penpot_index import latest_published

REPO = 'eugggeneee/journal'
FORMAT_TEMPLATE = Path(__file__).with_name('penpot_format_template.json')


def require(condition, message):
    if not condition:
        raise ValueError(message)


def source_policy(app, source):
    """Do not apply a new layout recipe to an earlier release's screenshots."""
    git_head(app, source)
    for path, expected in (('scripts/project/penpot-layout.txt', b'app-current-v2\n'),
                           ('scripts/screenshots/landscape-layout.txt', b'landscape-v1\n')):
        marker = subprocess.run(['git', '-C', str(app), 'show', f'{source}:{path}'],
                                capture_output=True, check=False)
        require(marker.returncode == 0 and marker.stdout == expected,
                'Unsupported release layout; use the recipe pinned to that release')
    return builder.PROFILES


def fresh_base(path, key):
    """Only import-format metadata, extracted from the former export; no old design objects."""
    template = json.loads(FORMAT_TEMPLATE.read_text())
    fid = uid(key, 'current-document')
    meta, doc = template['manifest'], template['document']
    meta['generatedBy'] = 'journal-native-atlas/1'
    meta['files'][0]['id'] = fid
    doc['id'] = fid
    with zipfile.ZipFile(path, 'x') as out:
        add_record(out, 'manifest.json', meta)
        add_record(out, f'files/{fid}.json', doc)
    return digest(path)


def capture_data(args, profiles):
    return builder.verified_inputs(args.app, args.recipe_root, args.originals,
        args.tag, args.source, args.recipe, args.key, expected_tag=args.tag,
        expected_source=args.source, profiles=profiles)


def independently_verify(base, base_sha, out, identity, profiles, data):
    captures, app_proofs = data
    archive = out / 'current.penpot'
    manifest = json.loads((out / 'captures.json').read_text())
    require(manifest.get('schema') == 'journal-penpot-app-current-v2'
            and manifest.get('identity') == identity and manifest.get('basePages') == 0
            and manifest.get('baseSHA256') == base_sha and manifest.get('profileCoverage') == list(profiles),
            'Wrong current-only manifest')
    require(manifest.get('receipts') == app_proofs,
            'Proof digest mismatch')
    app_rows = {(profile, path): (sha, *dims) for profile, (_, dims, files) in captures.items()
                for path, (_, sha) in files.items()}
    expected_profiles = Counter({p: 6 if p in builder.PROFILES[:2] else 1 for p in profiles})
    count = 1 + sum(expected_profiles.values())
    require(manifest.get('nativeImageCount') == len(app_rows)
            and manifest.get('newPages') == count, 'Manifest coverage counts changed')
    pages=gate.verify_current_archive(archive,manifest,app_rows,base=base,base_sha=base_sha,
                                      tag=identity['tag'],page_count=count,expected_profiles=expected_profiles)
    require(pages == count and digest(archive) == manifest['outputSHA256']
            and archive.stat().st_size == manifest['outputBytes'], 'Independent atlas readback failed')
    return manifest


def publication_stamp(meta, release):
    require(release.get('id') == meta['release_id'] and release.get('tag_name') == meta['tag']
            and release.get('draft') is False and release.get('prerelease') is (meta['channel'] == 'beta'),
            'Release publication identity changed')
    return builder.release_stamp(release.get('published_at'))


def run(args):
    require(os.environ.get('GITHUB_REPOSITORY') == REPO, 'Wrong repository')
    require(args.out.parent.is_dir() and not args.out.exists(), 'Atlas output must be new')
    git_head(args.recipe_root, args.recipe)
    profiles = source_policy(args.app, args.source)
    meta = identify(args.channel, args.tag, args.source)
    require(latest_published(args.channel,api=lambda route:api(route.lstrip("/")))==args.tag,
            "Refusing to build an older published Penpot version")
    require(recipe_digest(args.recipe_root, args.recipe) == args.recipe_digest
            and release_key(meta, args.recipe_digest, args.runner) == args.key, 'Capture recipe or key mismatch')
    published_at = publication_stamp(meta, api(f'releases/tags/{args.tag}'))
    args.out.mkdir()
    identity = dict(tag=args.tag, source=args.source, recipe=args.recipe, releaseKey=args.key, releasePublishedAt=published_at)
    try:
        with tempfile.TemporaryDirectory(prefix='current-penpot-', dir=args.out.parent) as tmp:
            base = Path(tmp) / 'format.penpot'
            base_sha = fresh_base(base, args.key)
            captures, app_proofs = capture_data(args, profiles)
            builder.build_current(base, args.out / 'current.penpot', args.out / 'captures.json', captures, app_proofs,
                           identity, expected_sha=base_sha,
                           expected_tag=args.tag, expected_source=args.source, profiles=profiles)
            # Re-run the exact source verifiers, then independently read every output record.
            evidence = capture_data(args, profiles)
            manifest = independently_verify(base, base_sha, args.out, identity, profiles, evidence)
        require(identify(args.channel, args.tag, args.source) == meta
                and latest_published(args.channel,api=lambda route:api(route.lstrip('/')))==args.tag,
                'Published release changed during atlas build')
        release = api(f'releases/tags/{args.tag}')
        require(publication_stamp(meta, release) == published_at, 'Release publication timestamp changed during build')
        notes_path = args.app / '.github/releases' / (args.tag + '.md')
        notes = notes_path.read_text().strip() if notes_path.is_file() else (release.get('body') or '').strip()
        require(bool(notes), 'Published changelog is required')
        receipt = dict(schema='journal-current-penpot-proof-v2', channel=args.channel, tag=args.tag,
                       notes=notes,
                       source=args.source, recipe=args.recipe, releaseId=meta['release_id'], release=meta,
                       run=int(os.environ['GITHUB_RUN_ID']), key=args.key, profiles=list(profiles),
                       atlasSHA256=manifest['outputSHA256'], atlasBytes=manifest['outputBytes'],
                       capturesSHA256=digest(args.out / 'captures.json'))
        (args.out / 'proof.json').write_text(json.dumps(receipt, sort_keys=True, indent=2, ensure_ascii=False)+'\n')
        print(json.dumps({k: receipt[k] for k in ('tag','source','profiles','atlasSHA256','atlasBytes')}, ensure_ascii=False))
    except BaseException:
        # A partial directory never becomes an upload. Do not retain misleading files.
        import shutil
        shutil.rmtree(args.out, ignore_errors=True)
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('app','recipe-root','originals','out'):
        parser.add_argument('--'+name, type=Path, required=True)
    parser.add_argument('--channel', choices=('beta','stable'), required=True)
    for name in ('tag','source','recipe','recipe-digest','key','runner'):
        parser.add_argument('--'+name, required=True)
    args = parser.parse_args()
    run(args)


if __name__ == '__main__':
    main()
