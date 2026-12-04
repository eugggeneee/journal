"""Исключить публикацию снимка, который успел устареть во время сборки."""
import json
from pathlib import Path
import subprocess
import sys

from material import REPO, releases


def fingerprint(pages):
    return [(r['tag'], r['date'], r['notes'],
             sorted((name,a['size'],a.get('digest'),a['browser_download_url']) for name,a in r['assets'].items()))
            for r in releases(pages)]


def check(directory):
    live = subprocess.check_output(['gh','api','--paginate','--slurp',f'repos/{REPO}/releases?per_page=100'])
    if fingerprint(json.loads(live)) != fingerprint(json.loads((directory/'releases.json').read_bytes())):
        raise SystemExit('Состав выпусков изменился во время сборки. Повторите публикацию.')
    for branch, checkout in [('main','.'),('screenshots',str(directory/'screens'))]:
        expected = subprocess.check_output(['git','-C',checkout,'rev-parse','HEAD'],text=True).strip()
        actual = subprocess.check_output(['git','ls-remote','origin','refs/heads/'+branch],text=True).split()[0]
        if expected == actual:
            continue
        if branch == 'main':
            subprocess.run(['git','fetch','--quiet','origin',actual], check=True)
            site_inputs = ['site','scripts/site','scripts/release/altstore_source.py','docs/logo.png','docs/logo-dark.png','docs/design/icon-variants',
                           'assets/icons/palette.json','assets/icons/preview','.github/workflows/site.yml']
            changed = subprocess.run(['git','diff','--quiet',expected,actual,'--',*site_inputs]).returncode
            if changed == 0:
                continue
        if expected != actual:
            raise SystemExit('Изменилась ветка '+branch+'. Повторите публикацию.')


if __name__ == '__main__':
    check(Path(sys.argv[1]))
