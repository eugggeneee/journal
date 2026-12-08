"""Страница «Выпуски»: последние версии и архив с поиском."""
from html import escape

from install import NAMES, file_button
from layout import PAGE_ART, head, human_date, icon, note_lines

KINDS = (('', 'Все'), ('stable', 'Стабильные'), ('beta', 'Беты'), ('rc', 'Кандидаты'))


def release_row(page, item, latest, cover):
    tag, channel = item['tag'], item['channel']
    ipa, ipa_sha = file_button(item, 'ios', 'btn sm')
    apk, apk_sha = file_button(item, 'android', 'btn sm')
    bullets = ''.join(f'<li>{escape(x)}</li>' for x in note_lines(item['notes']))
    notes = (f'<details class="fold" open><summary>Заметки автора с GitHub</summary><div><ul lang="ru">{bullets}</ul>'
             '<p>Описание взято со страницы выпуска и показано как есть.</p></div></details>') if bullets else ''
    picture = f'<figure><img src="{cover}" loading="lazy" width="800" alt="Journal {escape(tag)}"></figure>' if cover else ''
    newer = ''
    if channel == 'beta' and latest.get('stable') and latest['stable']['order'] > item['order']:
        newer = '<p class="hint">Стабильная версия новее этой беты.</p>'
    install = ''
    if latest.get(channel) and latest[channel]['tag'] == tag and channel in ('stable', 'beta'):
        install = page.link(f'install/?channel={channel}', 'Как установить', 'btn sm ghost')
    report = page.link(f'help/?version={tag}#feedback', 'Сообщить о проблеме', 'btn sm ghost')
    search = f'{tag} {channel} {item["date"]} {" ".join(note_lines(item["notes"]))}'
    return f'''<details class="rel" id="{escape(tag)}" name="release" data-search="{escape(search, quote=True)}" data-cat="{channel}">
<summary><span class="v">{escape(tag)}</span><span class="tag {channel}">{NAMES[channel]}</span><span class="d">{human_date(item["date"])}</span></summary>
<div><div>{newer}{notes}<div class="actions">{ipa}{apk}{install}{report}</div>{ipa_sha}{apk_sha}</div>{picture}</div></details>'''


def archive_page(page, items, latest, covers):
    cards = ''
    for channel in ('stable', 'beta'):
        item = latest.get(channel)
        if not item:
            continue
        ipa, _ = file_button(item, 'ios')
        apk, _ = file_button(item, 'android')
        cards += (f'<div class="panel {"pc" if channel == "stable" else ""}"><span class="tag {channel}">{NAMES[channel]}</span>'
                  f'<p class="tagname">{escape(item["tag"])}</p><p>Вышла {human_date(item["date"])}</p>'
                  f'<div class="actions">{ipa}{apk}</div>{page.link(f"install/?channel={channel}", "Как установить", "btn ghost sm")}</div>')
    chips = ''.join(f'<button type="button" class="chip" data-kind="{k}" aria-pressed="{"true" if not k else "false"}">{label}</button>' for k, label in KINDS)
    rows = ''.join(release_row(page, it, latest, covers.get(it['tag'])) for it in items)
    return (head('Выпуски', 'Все версии Journal, от новых к старым. Каждую можно скачать отдельно.', PAGE_ART['releases/'])
            + f'''<div class="wrap" data-filter-box><div class="latest">{cards}</div>
<div class="finder"><label class="vh" for="rq">Поиск по версиям</label><input id="rq" type="search" data-filter placeholder="Версия или слово из заметок" autocomplete="off"><span class="num"><b data-count-out>{len(items)}</b> выпусков</span></div>
<div class="chips" role="group" aria-label="Канал" style="margin-bottom:1.2rem">{chips}</div>
{rows}<p class="empty" data-empty hidden>Ничего не нашлось. Попробуйте другое слово.</p></div>''')
