#!/usr/bin/env python3
"""Regenerate the Journal facts page; optionally check a PR's documentation impact."""
from __future__ import annotations

import argparse
import difflib
import subprocess
import sys

from docs_sync_facts import OUT, ROOT, generate
from docs_sync_policy import check_impact


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--check', action='store_true', help='verify generated facts without writing')
    mode.add_argument('--write', action='store_true', help='regenerate the reference from this checkout')
    parser.add_argument('--base', metavar='REF', help='also validate handbook impact since the merge base with REF')
    args = parser.parse_args()
    if args.base and args.write:
        parser.error('--base используется с --check')
    try:
        text = generate()
        path = ROOT / OUT
        if args.write:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(text.encode('utf-8'))
            print(f'Обновлён {OUT}')
            return 0
        actual = path.read_bytes() if path.exists() else b''
        errors = []
        if actual != text.encode('utf-8'):
            changes = list(difflib.unified_diff(actual.decode().splitlines(), text.splitlines(),
                                               'в репозитории', 'из исходников', lineterm=''))
            errors.append(f'{OUT}: выполните python3 scripts/docs_sync.py --write\n' + '\n'.join(changes[:50]))
        if args.base:
            errors.extend(check_impact(args.base))
        if errors:
            print('\n\n'.join(errors), file=sys.stderr)
            return 1
        print('Документация сверена с исходниками.')
        return 0
    except (OSError, ValueError, KeyError, TypeError, SyntaxError, subprocess.CalledProcessError) as e:
        print(f'Не удалось проверить документацию: {e}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
