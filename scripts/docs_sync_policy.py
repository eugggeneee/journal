"""Documentation impact rules. Normal changes edit an article; no-impact reviews are scoped."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import re
import subprocess

from docs_sync_facts import ROOT

# First match owns a source. Each domain accepts only its own handbook or long-form guide.
DOMAINS = {
    'widgets': ('docs/handbook/engineering/native-widgets.md', 'docs/handbook/user/notifications-widgets.md'),
    'schedule': ('docs/handbook/user/home-schedule.md', 'docs/handbook/engineering/schedule-and-notifications.md'),
    'records': ('docs/handbook/user/records.md',),
    'notifications': ('docs/handbook/user/notifications-widgets.md', 'docs/handbook/engineering/schedule-and-notifications.md'),
    'design': ('docs/handbook/design/', 'docs/STYLE.md', 'docs/MOTION.md'),
    'user': ('docs/handbook/user/',),
    'data': ('docs/handbook/engineering/data-and-privacy.md', 'docs/handbook/user/settings-data.md',
             'docs/ARCHITECTURE.md', 'docs/THREAT-MODEL.md'),
    'delivery': ('docs/handbook/engineering/delivery.md', 'docs/handbook/reference/maintenance.md', 'docs/RELEASING.md', 'docs/TESTING.md',
                 'docs/PRERELEASES.md', 'docs/VERSIONING.md', 'CONTRIBUTING.md'),
}
RECEIPTS = '.github/docs-reviews/'


def git(root, *args):
    return subprocess.check_output(['git', *args], cwd=root)


def git_paths(root, *args):
    return [p.decode() for p in git(root, *args).split(b'\0') if p]


def changed(root, ref):
    revision = git(root, 'rev-parse', '--verify', '--end-of-options', ref + '^{commit}').decode().strip()
    base = git(root, 'merge-base', revision, 'HEAD').decode().strip()
    names = set(git_paths(root, 'diff', '--no-renames', '--name-only', '-z', base, '--'))
    names.update(git_paths(root, 'ls-files', '--others', '--exclude-standard', '-z'))
    return base, sorted(names)


def previous(root, base, path):
    proc = subprocess.run(['git', 'show', base + ':' + path], cwd=root, capture_output=True)
    return proc.stdout if proc.returncode == 0 else None


def lines_without_pins(text):
    # Only changing the pinned revision/comment of the same action is non-behavioural here.
    return re.sub(r'(?m)^([ \t-]*uses:\s*[\w.-]+/[\w./-]+@)[\w./-]+[ \t]*(?:#.*)?$', r'\1PIN', text)


def lines_without_dependencies(text):
    # Keep names: adding/removing a dependency is not a patch-only maintenance change.
    return re.sub(r'(?m)^([ \t]+[\w-]+:[ \t]+)\^?\d+\.\d+\.\d+(?:[-+][\w.-]+)?[ \t]*$', r'\1PIN', text)


def domain(root, base, path):
    if path == 'pubspec.lock' or path == 'lib/core/app_version.g.dart':
        return None  # lockfile-only maintenance and generated version mirror
    if path == 'pubspec.yaml' or path.startswith('.github/workflows/'):
        old = previous(root, base, path)
        file = root / path
        if old is not None and file.is_file() and not file.is_symlink():
            old_text, new_text = old.decode(), file.read_text(encoding='utf-8')
            if path == 'pubspec.yaml':
                def normalized(text):
                    text = re.sub(r'(?m)^version:.*$', 'version:', text)
                    return lines_without_dependencies(text)
            else:
                normalized = lines_without_pins
            if normalized(old_text) == normalized(new_text):
                return None
        return 'delivery'
    if (path.startswith(('scripts/widgets/', 'assets/widgets/', 'lib/logic/widget'))
            or re.search(r'^lib/ui/(?:[^/]+/)*widget[^/]*\.dart$', path)):
        return 'widgets'
    if path.startswith(('lib/ui/home/', 'lib/ui/schedule/', 'lib/logic/schedule/', 'lib/logic/bells.')):
        return 'schedule'
    if path.startswith(('lib/ui/grades/', 'lib/ui/absences/', 'lib/ui/tasks/', 'lib/logic/grade_calculator.',
                        'lib/logic/forecast.', 'lib/logic/heatmap.', 'lib/logic/limits.', 'lib/logic/stats.')):
        return 'records'
    if path.startswith(('lib/logic/reminders.', 'lib/ui/app/notification_sync.', 'lib/ui/app/reminder_field.')):
        return 'notifications'
    if path.startswith(('lib/ui/kit/', 'lib/ui/theme/', 'lib/core/palette', 'lib/core/app_icons',
                        'assets/icons/', 'assets/fonts/', 'scripts/icons/')):
        return 'design'
    if path.startswith(('lib/data/', 'lib/core/file_io.', 'lib/logic/bounded_http.')):
        return 'data'
    if path.startswith(('lib/', 'assets/')):
        return 'user'
    if path.startswith(('scripts/', 'android/', 'ios/', '.github/actions/', '.agents/skills/')) or path in ('.fvmrc', 'analysis_options.yaml'):
        return 'delivery'
    return None


def semantic(text):
    # A timestamp, Markdown comment, spacing/line-wrap or format-only change is not an article edit.
    text = re.sub(r'<!--.*?-->', '', text, flags=re.S)
    text = re.sub(r'(?mi)^.*(?:последнее обновление|дата обновления|last updated)\s*:.*$', '', text)
    return re.findall(r'[\w]+', text.casefold())


def matching_article(path, name):
    return path.endswith('.md') and any(path == p if p.endswith('.md') else path.startswith(p)
                                       for p in DOMAINS[name])


def article_updated(root, base, paths, name):
    for path in paths:
        file = root / path
        if not matching_article(path, name) or not file.is_file() or file.is_symlink():
            continue
        new = semantic(file.read_text(encoding='utf-8'))
        old = semantic((previous(root, base, path) or b'').decode())
        if len(new) >= 5 and old != new:
            return True
    return False


def fingerprint(root, base, paths):
    # Bind rationale to each old tree entry and the exact new bytes, not a changing branch SHA.
    h = hashlib.sha256()
    for path in sorted(paths):
        h.update(path.encode() + b'\0' + git(root, 'ls-tree', '-z', base, '--', path))
        file = root / path
        if file.is_symlink():
            h.update(b'L' + str(file.readlink()).encode())
        elif file.is_file():
            piece = hashlib.sha256()
            with file.open('rb') as f:
                for block in iter(lambda: f.read(1 << 20), b''):
                    piece.update(block)
            h.update(b'F' + piece.digest())
        else:
            h.update(b'D')
    return h.hexdigest()


def review_ok(root, receipt, name, digest):
    if not isinstance(receipt, dict) or set(receipt) != {'domain', 'fingerprint', 'reason', 'evidence'}:
        return False
    if receipt['domain'] != name or receipt['fingerprint'] != digest:
        return False
    reason, evidence = receipt['reason'], receipt['evidence']
    if not isinstance(reason, str) or len(semantic(reason)) < 6 or not isinstance(evidence, list) or not evidence:
        return False
    for s in evidence:
        if not isinstance(s, str) or not s.startswith(('test/', 'docs/handbook/')) or '..' in Path(s).parts:
            return False
        path = (root / s).resolve()
        if not path.is_relative_to(root.resolve()) or not path.is_file() or path.suffix not in {'.py', '.dart', '.kt', '.swift', '.md', '.json'}:
            return False
    return True


def check_impact(ref, root=ROOT):
    base, paths = changed(root, ref)
    impacted = {}
    reviews = []
    for path in paths:
        focus = domain(root, base, path)
        if focus:
            impacted.setdefault(focus, []).append(path)
        if path.startswith(RECEIPTS) and path.endswith('.json') and (root / path).is_file() and not (root / path).is_symlink():
            reviews.append(json.loads((root / path).read_text(encoding='utf-8')))
    errors = []
    for name, sources in impacted.items():
        if article_updated(root, base, paths, name):
            continue
        stamp = fingerprint(root, base, sources)
        if not any(review_ok(root, r, name, stamp) for r in reviews):
            errors.append(f"{name}: {', '.join(sources)}\n  Обновите статью: {', '.join(DOMAINS[name])}.\n"
                          f"  Если её смысл не изменился, обоснуйте решение в {RECEIPTS}<имя>.json "
                          f"(domain: {name}, fingerprint: {stamp}, reason, evidence).")
    return errors
