"""Страница установки: iPhone и Android, стабильный и бета-каналы, гайды."""
from html import escape
import json
from urllib.parse import quote

from guides import APK, GUIDES, OBTAINIUM, TRUST
from layout import PAGE_ART, head, human_date, icon
from material import BASE, ORIGIN

NAMES = {'stable': 'Стабильная версия', 'beta': 'Бета-версия', 'rc': 'Кандидат в релиз'}
REPO_URL = 'https://github.com/eugggeneee/journal'


def obtainium_url(beta):
    settings = {'includePrereleases': beta, 'fallbackToOlderReleases': True,
                'filterReleaseTitlesByRegEx': r'-beta\.\d+$' if beta else '',
                'apkFilterRegEx': r'-android\.apk$'}
    config = {'id': 'eugggeneee.journal', 'url': REPO_URL, 'author': 'eugggeneee', 'name': 'Journal',
              'preferredApkIndex': 0, 'additionalSettings': json.dumps(settings), 'overrideSource': None}
    return 'obtainium://app/' + quote(json.dumps(config), safe='')


def megabytes(size):
    return f'{size / 1048576:.1f}'.replace('.', ',') + ' МБ'


def file_button(release, platform, cls='btn'):
    ext = 'ipa' if platform == 'ios' else 'apk'
    asset = release['assets'].get(f'Journal-{release["tag"]}-{platform}.{ext}')
    if not asset:
        return f'<a class="{cls} alt" aria-disabled="true" role="link">Файл пока недоступен</a>', ''
    href = escape(asset['browser_download_url'], quote=True)
    button = f'<a class="{cls}" href="{href}">{icon("download")}Скачать {ext.upper()}, {megabytes(asset["size"])}</a>'
    digest = asset.get('digest', '').removeprefix('sha256:')
    sha = f'<details class="fold"><summary>SHA-256 для {ext.upper()}</summary><div><code>{escape(digest)}</code></div></details>' if digest else ''
    return button, sha


def steps(items):
    return '<ol class="steps">' + ''.join(
        f'<li>{text}<span class="see"><b>Что вы увидите.</b> {see}</span></li>' for text, see in items) + '</ol>'


def qr_block(src):
    if not src:
        return ''
    return (f'<div class="qr"><img src="{src}" width="128" height="128" loading="lazy" alt="QR-код этой страницы">'
            '<p>Наведите камеру телефона, чтобы продолжить установку на нём.</p></div>')


def panel(platform, release, latest, qr=None):
    """Блок установки одного канала. Не зависит от оболочки страницы, поэтому проверяется тестами."""
    tag, channel = release['tag'], release['channel']
    current = latest.get(channel)
    historical = not current or current['tag'] != tag
    button, sha = file_button(release, platform)
    note = 'Перед сменой канала сохраните резервную копию в настройках Journal.'
    if channel == 'rc':
        note += ' Кандидат в релиз ставится вручную.'
    if historical:
        note += ' Для этой версии используйте файл ниже.'
    if channel == 'beta' and latest.get('stable') and latest['stable']['order'] > release['order']:
        note += ' Стабильная версия новее этой беты.'
    tone = {'stable': 'stable', 'beta': 'beta', 'rc': 'rc'}[channel]
    meta = ''
    if platform == 'ios' and release.get('minIOS'):
        meta = f'<p>Нужна iOS или iPadOS {escape(release["minIOS"])} и новее.</p>'
    top = (f'<div class="panel pc"><span class="tag {tone}">{NAMES[channel]}</span>'
           f'<p class="display" style="font-size:clamp(2.6rem,7vw,5.5rem)">{escape(tag)}</p>{meta}<p>{note}</p>{qr_block(qr)}</div>')
    out = top
    if platform == 'ios':
        if channel != 'rc' and current and f'Journal-{current["tag"]}-ios.ipa' in current['assets']:
            source = ORIGIN + BASE + f'ios/{channel}.json'
            out += f'''<section class="block" id="classic-{channel}"><h2>AltStore Classic уже стоит</h2>
<p>Источник предлагает {escape(current["tag"])}. Установка займёт три нажатия.</p>
{steps([
    (f'<a class="btn sm" href="altstore-classic://source?url={quote(source, safe="")}">Добавить источник</a>', 'AltStore Classic откроется и спросит, добавить ли источник Journal.'),
    ('Подтвердите добавление в Classic и откройте Journal в новом источнике.', 'На карточке Journal есть кнопка Install.'),
    ('Нажмите Install и дождитесь конца загрузки.', 'Значок Journal появился на экране iPhone.')])}
<details class="fold"><summary>Не открывается? Добавьте адрес вручную</summary><div><p>В Classic откройте Sources, затем плюс, и вставьте адрес.</p>
<div class="copyrow"><input readonly id="source-{channel}" value="{source}" aria-label="Адрес источника"><button class="btn sm ghost" type="button" data-copy="source-{channel}">{icon("copy")}Скопировать</button></div></div></details></section>'''
        out += f'''<section class="block" id="ipa-{channel}"><h2>Установка из файла IPA</h2>
<p>Сохраните файл, затем в AltStore Classic или SideStore откройте My Apps, нажмите плюс и выберите IPA. Подойдёт и <a href="https://sideloadly.io/">Sideloadly</a>.</p>
<div class="actions">{button}</div>{sha}</section>'''
    else:
        out += f'''<section class="block" id="apk-{channel}"><h2>Скачать APK</h2>
<p>Файл ставится напрямую. Пошаговая инструкция ниже.</p><div class="actions">{button}</div>{sha}</section>'''
        if channel != 'rc' and current:
            out += f'''<section class="block" id="obtainium-{channel}"><h2>Обновления через Obtainium</h2>
<p>Кнопка добавит Journal с нужным каналом. Выпуск сейчас: {escape(current["tag"])}.</p>
<div class="actions"><a class="btn" href="{obtainium_url(channel == "beta")}">Добавить в Obtainium</a></div></section>'''
    return out


def guide_tabs():
    tabs, panes = '', ''
    for index, (key, g) in enumerate(GUIDES.items()):
        selected = 'true' if index == 0 else 'false'
        tabs += f'<button type="button" role="tab" data-tab="{key}" aria-selected="{selected}">{g["title"]}</button>'
        label, url = g['download']
        extra = ''
        if key == 'windows':
            extra = '<p><a href="https://www.apple.com/itunes/download/win64">iTunes для 64-битной Windows</a>, <a href="https://www.apple.com/itunes/download/win32">iTunes для 32-битной</a>.</p>'
        panes += (f'<div data-pane="{key}" id="{key}"><div class="actions"><a class="btn alt sm" href="{url}">{label}</a></div>{extra}'
                  f'{steps(g["steps"] + [TRUST, ("Откройте Classic, вернитесь на эту страницу и добавьте источник выбранного канала.", "В Classic в списке источников есть Journal.")])}'
                  f'<p><a href="{g["source"]}">Официальная инструкция AltStore</a></p></div>')
    return f'<div data-tabs><div class="seg" role="tablist" aria-label="Компьютер">{tabs}</div><div style="margin-top:1rem">{panes}</div></div>'


def install_page(page, latest, qr_names):
    stable, beta = latest.get('stable'), latest.get('beta')
    channels = [c for c in ('stable', 'beta') if c in latest]
    if not channels:
        return head('Установка', 'Выпусков пока нет. Загляните позже.', PAGE_ART['install/']) + '<div class="wrap"><p class="empty">Опубликованных версий Journal ещё нет.</p></div>'
    channel_buttons = ''.join(
        f'<button type="button" data-set-channel="{c}" aria-pressed="{"true" if c == "stable" else "false"}">{NAMES[c]}, {escape(latest[c]["tag"])}</button>'
        for c in channels)
    chooser = f'''<div class="tabs"><div class="seg" role="group" aria-label="Телефон"><button type="button" data-set-platform="ios" aria-pressed="true">iPhone и iPad</button><button type="button" data-set-platform="android" aria-pressed="false">Android</button></div>
<div class="seg" role="group" aria-label="Канал">{channel_buttons}</div></div>'''
    update = ('<p class="hint ok" id="update" hidden data-stable="' + (stable['tag'] if stable else '') + '" '
              'data-pending="Эта версия ещё публикуется. Сайт обновится через несколько минут, зайдите позже." '
              'data-ready="Эта версия уже доступна. Обновите Journal в том же приложении, через которое устанавливали: AltStore Classic или Obtainium."></p>')
    body = ''
    for platform in ('ios', 'android'):
        wrapper = ''
        for channel in channels:
            qr = qr_names.get((platform, channel))
            wrapper += f'<div data-platform="{platform}" data-channel="{channel}">{panel(platform, latest[channel], latest, qr)}</div>'
        if platform == 'ios':
            wrapper += f'''<div data-platform="ios"><section class="block" id="first"><h2>Устанавливаю впервые</h2>
<p>Для iPhone нужен компьютер: AltServer кладёт на телефон AltStore Classic, а уже через него ставится Journal. Выберите свою систему.</p>{guide_tabs()}
<p>Бесплатная подпись Apple живёт семь дней. <a href="{BASE}help/#refresh">Как продлить</a>.</p></section></div>'''
        else:
            wrapper += f'''<div data-platform="android"><section class="block" id="apk-guide"><h2>{APK["title"]}</h2>{steps(APK["steps"])}<p><a href="{APK["source"]}">Справка Android</a></p></section>
<section class="block" id="obtainium-guide"><h2>{OBTAINIUM["title"]}</h2>
<p>Адрес репозитория:</p><div class="copyrow"><input readonly id="repo-url" value="{REPO_URL}" aria-label="Адрес репозитория"><button class="btn sm ghost" type="button" data-copy="repo-url">{icon("copy")}Скопировать</button></div>
<p>Для беты включите предварительные версии и задайте фильтр названия: <code>-beta\\.[0-9]+$</code></p>
{steps(OBTAINIUM["steps"])}<p><a href="{OBTAINIUM["source"]}">Документация Obtainium</a></p></section></div>'''
        body += wrapper
    return (head('Установка', 'Выберите телефон и канал. Сайт проведёт по шагам и скажет, что должно получиться.', PAGE_ART['install/'])
            + f'<div class="wrap" data-install>{chooser}{update}{body}<div class="actions" style="margin-top:1rem"><button class="btn ghost sm" type="button" data-share>Поделиться страницей</button></div></div>')
