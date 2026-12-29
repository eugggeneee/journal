"""Проверка локальных скиллов, карты проекта и лицензированных источников."""
from pathlib import Path
import hashlib
import json
import re
import unittest


ROOT = Path(__file__).resolve().parents[2]
SKILLS = ROOT / '.agents' / 'skills'
LINK = re.compile(r'\]\((\.agents/skills/[a-z0-9-]+/SKILL\.md)\)')
HEX40 = re.compile(r'[0-9a-f]{40}')
HEX64 = re.compile(r'[0-9a-f]{64}')


def check_source_manifest(root, manifest):
    """Never fetch or execute source. Check closed local references and hashes."""
    errors = []
    actual = set()
    sources = manifest.get('sources', [])
    if manifest.get('schema') != 1 or not sources:
        return ['missing or unsupported manifest']
    seen = set()
    for entry in sources + manifest.get('reference_only', []):
        key = (entry.get('repository'), entry.get('revision'), entry.get('upstream_path'))
        if key in seen:
            errors.append(f'duplicate source: {key}')
        seen.add(key)
        repo, revision, path = key
        if not isinstance(repo, str) or not re.fullmatch(r'[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+', repo):
            errors.append(f'invalid repository: {repo}')
        if not isinstance(revision, str) or not HEX40.fullmatch(revision):
            errors.append(f'invalid revision: {revision}')
        if not isinstance(path, str) or not path.endswith('SKILL.md') or Path(path).is_absolute() or '..' in Path(path).parts:
            errors.append(f'invalid source path: {path}')
        if not entry.get('license'):
            errors.append(f'missing licence: {key}')
    names = set()
    for entry in sources:
        name = entry.get('name')
        if name in names:
            errors.append(f'duplicate name: {name}')
        names.add(name)
        for field in ('skill_sha256', 'license_sha256'):
            if not isinstance(entry.get(field), str) or not HEX64.fullmatch(entry[field]):
                errors.append(f'invalid {field}: {name}')
        files = entry.get('files', [])
        if entry.get('mode') == 'pinned-link':
            if files or entry.get('local_license'):
                errors.append(f'link-only source has local files: {name}')
            continue
        if entry.get('mode') != 'vendor-reference' or not files or not entry.get('local_license'):
            errors.append(f'invalid vendor source: {name}')
            continue
        license_path = entry.get('local_license')
        for record in files:
            if record.get('local_normalization') not in ('none', 'trailing horizontal whitespace only') or not HEX64.fullmatch(record.get('upstream_sha256', '')):
                errors.append(f'invalid normalization: {name}')
            elif record['local_normalization'] == 'none' and record.get('sha256') != record['upstream_sha256']:
                errors.append(f'unmodified digest mismatch: {name}')
        records = files + [{'path': license_path, 'sha256': entry.get('local_license_sha256')}]
        if len([f for f in files if f.get('upstream_path') == entry.get('upstream_path') and f.get('upstream_sha256') == entry.get('skill_sha256')]) != 1:
            errors.append(f'no exact SKILL copy: {name}')
        for record in records:
            value = record.get('path')
            if not isinstance(value, str):
                errors.append(f'invalid local reference: {name}')
                continue
            rel = Path(value)
            if rel.is_absolute() or '..' in rel.parts or not value.startswith('.agents/references/'):
                errors.append(f'path escapes reference directory: {value}')
                continue
            path = root / rel
            if path.suffix not in ('.md', '.dart', '.txt') or any(p.is_symlink() for p in (path, *path.parents) if p != root):
                errors.append(f'unsafe reference: {value}')
                continue
            actual.add(value)
            if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != record.get('sha256'):
                errors.append(f'reference checksum: {value}')
    existing = {p.relative_to(root).as_posix() for p in (root / '.agents' / 'references').rglob('*') if p.is_file() or p.is_symlink()}
    if existing != actual:
        errors.append('reference inventory mismatch')
    return errors


class AgentSkillsTest(unittest.TestCase):
    def test_project_map_indexes_every_skill(self):
        actual = {p.relative_to(ROOT).as_posix() for p in SKILLS.glob('*/SKILL.md')}
        listed = set(LINK.findall((ROOT / 'AGENTS.md').read_text(encoding='utf-8')))
        self.assertTrue(actual, 'Нет локальных скиллов проекта')
        self.assertEqual(listed, actual)

    def test_skill_frontmatter_and_folder_names(self):
        for folder in SKILLS.iterdir():
            if not folder.is_dir():
                continue
            with self.subTest(skill=folder.name):
                raw = (folder / 'SKILL.md').read_text(encoding='utf-8')
                match = re.fullmatch(r'---\nname: ([a-z0-9-]+)\ndescription: ([^\n]+)\n---\n(.+)', raw, re.S)
                self.assertIsNotNone(match, 'Ожидаются имя, описание и инструкция')
                name, description, body = match.groups()
                self.assertRegex(name, r'^[a-z0-9]+(?:-[a-z0-9]+)*$')
                self.assertEqual(name, folder.name)
                self.assertLessEqual(len(name), 64)
                self.assertLessEqual(len(description), 1024)
                self.assertTrue(body.strip())
                self.assertEqual({p.name for p in folder.iterdir()}, {'SKILL.md'})
                self.assertFalse((folder / 'SKILL.md').is_symlink())

    def load_manifest(self):
        return json.loads((ROOT / '.agents' / 'skill-sources.json').read_text(encoding='utf-8'))

    def test_reference_provenance(self):
        self.assertEqual(check_source_manifest(ROOT, self.load_manifest()), [])

    def test_reject_duplicate_source_and_mutable_revision(self):
        manifest = self.load_manifest()
        manifest['sources'].append(dict(manifest['sources'][0]))
        manifest['sources'][0]['revision'] = 'main'
        errors = check_source_manifest(ROOT, manifest)
        self.assertTrue(any('invalid revision' in error for error in errors))
        self.assertTrue(any('duplicate name' in error for error in errors))

    def test_reject_wrong_checksum_and_out_of_scope_file(self):
        manifest = self.load_manifest()
        entry = next(s for s in manifest['sources'] if s['files'])
        entry['files'][0]['sha256'] = '0' * 64
        entry['files'].append({'path': '../../credentials.txt', 'sha256': '0' * 64})
        errors = check_source_manifest(ROOT, manifest)
        self.assertTrue(any('reference checksum' in error for error in errors))
        self.assertTrue(any('path escapes' in error for error in errors))
