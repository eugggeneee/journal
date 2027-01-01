"""Build and independently verify only the exact published Journal source's native atlas.

No historical Penpot pages are copied. The old stable release had no system
widget implementation or landscape capture layout; this exception is bound to
its exact known source and checked against its tracked files.
"""
from __future__ import annotations

import argparse
from collections import Counter
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import zipfile

import penpot_current_builder as builder
import penpot_current_gate as gate
import penpot_beta27 as native
from penpot_records import add_record, digest, git_head, uid
from app_release import identify, recipe_digest, release_key, api
from penpot_index import latest_published

REPO = 'eugggeneee/journal'
LEGACY_STABLE = ('v1.1.0', '007c3efcec2b79f11f93aa5964d01253cf65dcfd')
FORMAT_TEMPLATE = Path(__file__).with_name('penpot_format_template.json')


def require(condition, message):
    if not condition:
        raise ValueError(message)


def source_policy(app, tag, source):
    git_head(app, source)
    paths = set(subprocess.check_output(['git', '-C', str(app), 'ls-files'], text=True).splitlines())
    marker = app / 'scripts/screenshots/landscape-layout.txt'
    actual = marker.read_text().strip() if marker.is_file() else None
    if (tag, source) == LEGACY_STABLE:
        # Pinned actual tree: no native widget registrations or templates,
        # no native widget acceptance harness, no landscape source layout.
        require(actual is None and not any(p.startswith(('scripts/widgets/', 'scripts/acceptance/',
                    'test/fixtures/widgets/', 'ios/', 'android/')) for p in paths),
                'Historical stable widget/profile inventory differs')
        for path in ('scripts/icons/setup_ios.py', 'scripts/icons/setup_android.py',
                     'scripts/project/create_native.py', 'pubspec.yaml', '.github/workflows/release.yml'):
            require(path in paths, 'Historical source platform preparation missing')
            data = (app / path).read_text()
            require(not re.search(r'WidgetKit|AppWidget|JournalWidgets|home_widget|widget extension|app-extension',
                                  data, flags=re.I), 'Historical stable contains unexpected native widget integration')
        return builder.PROFILES[:2], 'not-present-at-released-source'
    require(actual == 'landscape-v1', 'No supported wide screenshot source for this release')
    require({'scripts/acceptance/apple.sh', '.github/workflows/widget-probes.yml'} <= paths
            and any(p.startswith('test/fixtures/widgets/v2/') for p in paths),
            'Missing exact native widget V2 recipe; do not infer widget coverage')
    return builder.PROFILES, 'verified'


def discover_receipts(source, tag):
    """Select a complete exact release/widget run; never PR, old source or partial evidence."""
    errors = []
    for workflow in ('release.yml', 'widget-probes.yml'):
        response = api(f'actions/workflows/{workflow}/runs?head_sha={source}&status=success&per_page=100')
        runs = response['workflow_runs']
        require(len(runs) == response['total_count'], 'Native receipt lookup is incomplete; specify exact run')
        for run in sorted(runs, key=lambda x: int(x['id']), reverse=True):
            rid = run['id']
            try:
                return native.native_receipts(rid, source, release_tag=tag)
            except ValueError as exc:
                errors.append(f'{rid}: {exc}')
    raise ValueError('No complete unexpired exact native widget matrix; ' + '; '.join(errors[-5:]))


def native_files(source, tag, output, widget_run=None):
    run, receipts = (native.native_receipts(widget_run, source, release_tag=tag)
                     if widget_run else discover_receipts(source, tag))
    native.extract({'widgetArtifacts': receipts}, output)
    return run, receipts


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


def capture_data(args, profiles, widget_status):
    captures, app_proofs = builder.verified_inputs(args.app, args.recipe_root, args.originals,
        args.tag, args.source, args.recipe, args.key, expected_tag=args.tag,
        expected_source=args.source, profiles=profiles)
    if widget_status == 'verified':
        from penpot_current_widgets import load_widgets
        widgets, widget_proofs = load_widgets(args.widgets, args.source, app=args.app)
    else:
        require(not args.widgets.exists(), 'Legacy stable has no widget artifact inventory')
        widgets, widget_proofs = [], {}
    return captures, app_proofs, widgets, widget_proofs


def independently_verify(base, base_sha, out, identity, profiles, widget_status, data):
    captures, app_proofs, widget_rows, widget_proofs = data
    archive = out / 'current.penpot'
    manifest = json.loads((out / 'captures.json').read_text())
    require(manifest.get('schema') == 'journal-penpot-app-widget-current-v1'
            and manifest.get('identity') == identity and manifest.get('basePages') == 0
            and manifest.get('baseSHA256') == base_sha and manifest.get('profileCoverage') == list(profiles)
            and manifest.get('widgetStatus') == widget_status, 'Wrong current-only manifest')
    require(manifest.get('receipts') == app_proofs and manifest.get('widgetReceipts') == widget_proofs,
            'Proof digest mismatch')
    app_rows = {(profile, path): (sha, *dims) for profile, (_, dims, files) in captures.items()
                for path, (_, sha) in files.items()}
    wrows = {(r['profile'], r['path']): (r['sha256'], r['width'], r['height']) for r in widget_rows}
    require(len(wrows) == len(widget_rows), 'Duplicate native widget rows')
    expected_profiles = Counter({p: 6 if p in builder.PROFILES[:2] else 1 for p in profiles})
    widget_pages = 2 if widget_status == 'verified' else 0
    count = 1 + widget_pages + sum(expected_profiles.values())
    require(manifest.get('nativeImageCount') == len(app_rows) and manifest.get('widgetImageCount') == len(wrows)
            and manifest.get('newPages') == count, 'Manifest coverage counts changed')
    pages=gate.verify_current_archive(archive,manifest,app_rows,wrows,base=base,base_sha=base_sha,
                                      tag=identity['tag'],page_count=count,expected_profiles=expected_profiles,
                                      widget_pages=widget_pages)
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
    profiles, widget_status = source_policy(args.app, args.tag, args.source)
    meta = identify(args.channel, args.tag, args.source)
    require(latest_published(args.channel,api=lambda route:api(route.lstrip("/")))==args.tag,
            "Refusing to build an older published Penpot version")
    require(recipe_digest(args.recipe_root, args.recipe) == args.recipe_digest
            and release_key(meta, args.recipe_digest, args.runner) == args.key, 'Capture recipe or key mismatch')
    published_at = publication_stamp(meta, api(f'releases/tags/{args.tag}'))
    args.out.mkdir()
    widget_run, artifacts = None, {}
    identity = dict(tag=args.tag, source=args.source, recipe=args.recipe, releaseKey=args.key, releasePublishedAt=published_at)
    try:
        if widget_status == 'verified':
            widget_run, artifacts = native_files(args.source, args.tag, args.widgets, args.widget_run)
        with tempfile.TemporaryDirectory(prefix='current-penpot-', dir=args.out.parent) as tmp:
            base = Path(tmp) / 'format.penpot'
            base_sha = fresh_base(base, args.key)
            captures, app_proofs, widgets, widget_proofs = capture_data(args, profiles, widget_status)
            builder.build_current(base, args.out / 'current.penpot', args.out / 'captures.json', captures, app_proofs,
                           identity, widget_rows=widgets, widget_receipts=widget_proofs, expected_sha=base_sha,
                           expected_tag=args.tag, expected_source=args.source,  profiles=profiles, widget_status=widget_status)
            # Re-run the exact app/native source verifiers, then independently read every output record.
            evidence = capture_data(args, profiles, widget_status)
            manifest = independently_verify(base, base_sha, args.out, identity, profiles, widget_status, evidence)
        require(identify(args.channel, args.tag, args.source) == meta
                and latest_published(args.channel,api=lambda route:api(route.lstrip('/')))==args.tag,
                'Published release changed during atlas build')
        if widget_run:
            require(native.native_receipts(widget_run['id'], args.source, release_tag=args.tag) == (widget_run, artifacts),
                    'Native proof changed during atlas build')
        release = api(f'releases/tags/{args.tag}')
        require(publication_stamp(meta, release) == published_at, 'Release publication timestamp changed during build')
        notes_path = args.app / '.github/releases' / (args.tag + '.md')
        notes = notes_path.read_text().strip() if notes_path.is_file() else (release.get('body') or '').strip()
        require(bool(notes), 'Published changelog is required')
        receipt = dict(schema='journal-current-penpot-proof-v1', channel=args.channel, tag=args.tag,
                       notes=notes,
                       source=args.source, recipe=args.recipe, releaseId=meta['release_id'], release=meta,
                       run=int(os.environ['GITHUB_RUN_ID']), key=args.key, profiles=list(profiles),
                       widgetStatus=widget_status, widgetRun=widget_run, widgetArtifacts=artifacts,
                       atlasSHA256=manifest['outputSHA256'], atlasBytes=manifest['outputBytes'],
                       capturesSHA256=digest(args.out / 'captures.json'))
        (args.out / 'proof.json').write_text(json.dumps(receipt, sort_keys=True, indent=2, ensure_ascii=False)+'\n')
        print(json.dumps({k: receipt[k] for k in ('tag','source','profiles','widgetStatus','atlasSHA256','atlasBytes')}, ensure_ascii=False))
    except BaseException:
        # A partial directory never becomes an upload. Do not retain misleading files.
        import shutil
        shutil.rmtree(args.out, ignore_errors=True)
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('app','recipe-root','originals','widgets','out'):
        parser.add_argument('--'+name, type=Path, required=True)
    parser.add_argument('--channel', choices=('beta','stable'), required=True)
    for name in ('tag','source','recipe','recipe-digest','key','runner'):
        parser.add_argument('--'+name, required=True)
    parser.add_argument('--widget-run', type=int)
    args = parser.parse_args()
    require(args.widget_run is None or args.widget_run > 0, 'Invalid widget run ID')
    run(args)


if __name__ == '__main__':
    main()
