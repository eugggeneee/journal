"""Выполняется только в закрытом репозитории получателя."""
import base64
import json
import os
import re
import subprocess

from nacl.public import PrivateKey, SealedBox
from nacl.exceptions import CryptoError


def api(endpoint, *args, body=None):
    command = ['gh', 'api', endpoint, *args]
    if body is not None:
        command += ['--input', '-']
    return json.loads(subprocess.check_output(command, input=None if body is None else json.dumps(body).encode()))


def issues(repo, state):
    return [issue for page in api(f'repos/{repo}/issues?state={state}&per_page=100', '--paginate', '--slurp')
            for issue in page if 'pull_request' not in issue]


def main():
    inbox = os.environ['GITHUB_REPOSITORY']
    if not api('repos/'+inbox)['private']:
        raise RuntimeError('Требуется закрытый репозиторий')
    received = {line for issue in issues(inbox, 'all') for line in (issue['body'] or '').splitlines() if line.startswith('<!-- journal:')}
    box = SealedBox(PrivateKey(base64.b64decode(os.environ['JOURNAL_PRIVATE_KEY'], validate=True)))
    for issue in issues('eugggeneee/journal', 'all'):
        marker = f'<!-- journal:{issue["id"]} -->'
        match = re.fullmatch(r'Journal/1 ([A-Za-z0-9+/=]{64,50000})', (issue['body'] or '').strip())
        if not match or marker in received:
            continue
        try:
            decoded = box.decrypt(base64.b64decode(match[1],validate=True))
            data = json.loads(decoded)
            if not isinstance(data, dict) or not isinstance(data.get('message'), str):
                continue
        except (ValueError, TypeError, CryptoError):
            continue
        # Отступ сохраняет текст пользователя как код Markdown и исключает упоминания.
        lines = [marker,issue['html_url'],'']
        for key in ('kind','platform','version','message','contact','publish'):
            lines += [key,''] + ['    '+line for line in str(data.get(key,'')).splitlines()] + ['']
        api('repos/'+inbox+'/issues',body={'title':f'Journal #{issue["number"]}', 'body':'\n'.join(lines),
                                          'assignees':[inbox.split('/',1)[0]]})
        received.add(marker)


if __name__ == '__main__':
    main()
