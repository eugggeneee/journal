"""Страницы установки привязаны к фактическим файлам выпуска."""
from html import escape
import json
from urllib.parse import quote

from material import BASE, ORIGIN


def obtainium_url(beta):
    settings = {'includePrereleases': beta, 'fallbackToOlderReleases': True,
                'filterReleaseTitlesByRegEx': r'-beta\.\d+$' if beta else '',
                'apkFilterRegEx': r'-android\.apk$'}
    config = {'id':'eugggeneee.journal', 'url':'https://github.com/eugggeneee/journal',
              'author':'eugggeneee', 'name':'Journal', 'preferredApkIndex':0,
              'additionalSettings':json.dumps(settings), 'overrideSource':None}
    return 'obtainium://app/' + quote(json.dumps(config), safe='')


def install(page, platform, release, latest, gallery):
    t, link = page.t, page.link
    tag, channel = release['tag'], release['channel']
    device = 'iPhone / iPad' if platform == 'ios' else 'Android'
    names = {'stable': t('Стабильная версия','Стабільная версія','Stable release'),
             'beta': t('Бета-версия','Бэта-версія','Beta release'), 'rc': 'Release candidate'}
    title = t('Установка на ','Усталяванне на ','Install on ') + device
    ext = 'ipa' if platform == 'ios' else 'apk'
    asset = release['assets'].get(f'Journal-{tag}-{platform}.{ext}')
    button = t('Файл пока недоступен','Файл пакуль недаступны','File currently unavailable')
    if asset:
        download = t('Скачать ','Спампаваць ','Download ') + ext.upper()
        button = f'<a class="button" href="{escape(asset["browser_download_url"], quote=True)}">{download} · {asset["size"]/1048576:.1f} MB</a>'
        digest = asset.get('digest','').removeprefix('sha256:')
        if digest:
            button += f'<details><summary>SHA-256</summary><code>{escape(digest)}</code></details>'
    current = latest.get(channel)
    historical = not current or current['tag'] != tag
    guide = link('help/apk/' if platform == 'android' else 'help/windows/',
                 t('Пошаговая инструкция','Пакрокавая інструкцыя','Step-by-step guide'))
    sections = ''
    choice = ''
    if platform == 'ios' and release.get('minIOS'):
        choice += '<p>Journal · iOS / iPadOS '+escape(release['minIOS'])+'+</p>'
    if platform == 'ios':
        if channel != 'rc' and current and f'Journal-{current["tag"]}-ios.ipa' in current['assets']:
            source = ORIGIN + BASE + 'ios/' + channel + '.json'
            label = t('Добавить источник','Дадаць крыніцу','Add source')
            choice += f'<div class="installer-choice"><a class="button" href="#classic">{t("Classic уже установлен","Classic ужо ўсталяваны","I have Classic")}</a><a class="button alt" href="#first">{t("Устанавливаю впервые","Усталёўваю ўпершыню","First installation")}</a></div>'
            sections += f'''<section id="classic"><h2>AltStore Classic</h2><p>{t('Источник предлагает','Крыніца прапануе','This source offers')} {current["tag"]}.</p>
<a class="button" href="altstore-classic://source?url={quote(source,safe='')}">{label} · {names[channel]}</a>
<p>{t('В Classic подтвердите добавление, откройте Journal в новом источнике и нажмите кнопку установки.',
'У Classic пацвердзіце даданне, адкрыйце Journal у новай крыніцы і націсніце кнопку ўсталявання.',
'Confirm in Classic, open Journal in the new source and tap Install.')}</p>
<label>Sources → + <input readonly id="source-url" value="{source}"></label>
<button type="button" data-copy="source-url" data-done="{t('Скопировано','Скапіявана','Copied')}">{t('Скопировать адрес','Скапіяваць адрас','Copy URL')}</button>
<p id="first">{t('Устанавливаете Classic впервые? Выберите компьютер.','Усталёўваеце Classic упершыню? Выберыце камп’ютар.','Setting up Classic for the first time? Choose your computer.')}</p><div class="actions">{link('help/windows/','Windows','button alt')}{link('help/mac/','macOS','button alt')}</div></section>'''
        sections += f'''<section id="ipa"><h2>{t('Установка из IPA','Усталяванне з IPA','Install from IPA')}</h2>
<p>{t('Сохраните файл, затем в AltStore Classic или SideStore откройте My Apps → + и выберите IPA.',
'Захавайце файл. У AltStore Classic або SideStore адкрыйце My Apps → + і выберыце IPA.',
'Save the file, then choose My Apps → + in AltStore Classic or SideStore and select the IPA.')}</p>{button}
<p><a href="https://docs.sidestore.io/docs/installation/install">SideStore</a> · <a href="https://sideloadly.io/">Sideloadly</a></p></section>'''
    else:
        sections = f'<section><h2>APK</h2><p>{t("Скачайте файл и откройте его в загрузках браузера.","Спампуйце файл і адкрыйце яго ў спампаваных файлах браўзера.","Download the file and open it in your browser’s downloads.")}</p>{button}<p>{guide}</p></section>'
        if current:
            sections += f'<section><h2>Obtainium</h2><p>{t("Настроить обновления канала","Наладзіць абнаўленні канала","Set up channel updates")} · {current["tag"]}</p><a class="button" href="{obtainium_url(channel=="beta")}">{t("Добавить в Obtainium","Дадаць у Obtainium","Add to Obtainium")}</a><p>{link("help/obtainium/",t("Ручная настройка","Ручное наладжванне","Manual setup"))}</p></section>'
    update = t('Устанавливали через AltStore Classic или Obtainium? Обновите Journal в том же приложении.',
               'Усталёўвалі праз AltStore Classic або Obtainium? Абнавіце Journal у той жа праграме.',
               'Installed with AltStore Classic or Obtainium? Update Journal in that same app.')
    note = t('Перед сменой канала сохраните резервную копию в настройках Journal.',
             'Перад зменай канала захавайце рэзервовую копію ў наладах Journal.',
             'Export a backup in Journal settings before switching channels.')
    if channel == 'rc':
        note += ' ' + t('Кандидат в релиз доступен для ручной установки.', 'Кандыдат у выпуск даступны для ручнога ўсталявання.', 'Install this release candidate manually.')
    if historical:
        note += ' ' + t('Для этой версии используйте файл ниже.','Для гэтай версіі выкарыстоўвайце файл ніжэй.','For this version use the file below.')
    if channel == 'beta' and latest.get('stable') and latest['stable']['order'] > release['order']:
        note += ' ' + t('Стабильная версия новее этой беты.','Стабільная версія навейшая за гэту бэту.','The stable release is newer than this beta.')
    preview = ''
    if gallery and gallery.tag == tag:
        cover = gallery.image('mockups/overview.webp',800)
        preview = f'<figure><img src="{cover}" alt="Journal {gallery.tag}" width="800" loading="lazy"><figcaption>{t("Кадры версии","Здымкі версіі","Screenshots from")} {gallery.tag}</figcaption></figure>'
    return f'<article class="article"><p>{names[channel]} · {tag}</p><h1>{title}</h1>{choice}<p>{note}</p><p id="update" data-tag="{tag}" data-pending="{t('Обнаружена новая версия. Сайт обновляется. Проверьте страницу позже.','Знойдзена новая версія. Сайт абнаўляецца. Праверце старонку пазней.','A newer release is available. The site is updating. Check back shortly.')}">{update}</p>{sections}{preview}</article>'
