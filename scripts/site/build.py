"""Собрать статический сайт из снимка Releases и checkout ветки screenshots."""
import argparse
import hashlib
import json
from html import escape
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import mkdtemp

from catalog_media import attach
from gallery_labels import scene_name
from guides import GUIDES, guide
from feedback import feedback
from help_pages import TOPICS, help_topic, not_found
from home import home
from history import history
from install import install
from layout import LANGS, NAV, Page, chooser
from material import BASE, ORIGIN, Gallery, read_json, releases

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'release'))
from altstore_source import make_source


def save(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding='utf-8')


def catalog(output, release, gallery, inputs):
    tag = release['tag']
    channel = release['channel']
    filename = f'Journal-{tag}-ios.ipa'
    if filename not in release['assets']:
        return
    source = make_source(release['raw'], inputs / filename)
    app = source['apps'][0]
    app['versions'][0]['localizedDescription'] = release['notes']
    release['minIOS'] = app['versions'][0]['minOSVersion']
    attach(output,release,gallery,source)
    text = json.dumps(source, ensure_ascii=False, indent=2) + '\n'
    save(output / 'ios' / (channel+'.json'), text)
    if channel == 'stable':
        save(output / 'ios/source.json', text)


def localized(page, output, items, latest, galleries, palette, historical):
    t, link = page.t, page.link
    def write(route, title, content):
        page.write(output, route, title, content)
    def intro(title, content):
        return f'<section class="intro"><h1>{title}</h1>{content}</section>'
    def row(route, text):
        return link(route, text, 'row')
    def platforms(prefix=''):
        return ''.join(link(prefix + platform + '/', title, 'button alt')
                       for platform,title in [('ios','iPhone / iPad'),('android','Android')])
    write('', t('Дневник студента МГТЭК','Дзённік навучэнца МГТЭК','Student journal for MGTK'),
          home(page,galleries['stable'],palette,latest.get('stable'),latest.get('beta')))
    archive = ''
    for item in items:
        tag, channel = item['tag'], item['channel']
        prefix = 'releases/'+tag+'/'
        archive += f'<div data-search="{tag} {channel}">{row(prefix,tag+" · "+item["date"])}</div>'
        label = t('Заметки автора в GitHub','З GitHub · на мове аўтара','From GitHub · original language')
        notes = ''.join(f'<p lang="ru">{escape(line.lstrip("-* "))}</p>' for line in item['notes'].splitlines() if line.strip())
        report = link('feedback/?version='+tag,t('Сообщить о проблеме','Паведаміць пра праблему','Report a problem'))
        content = f'<article class="article"><p>{channel} · {item["date"]}</p><h1>Journal {tag}</h1><details open><summary>{label}</summary><p>{t("Описание взято со страницы выпуска.","Апісанне ўзята са старонкі выпуску і падаецца ў арыгінале.","These notes appear in the author’s original language.")}</p>{notes}</details><div class="actions">{platforms(prefix)}</div><p>{report}</p></article>'
        if tag in historical:
            content += f'<figure><img loading="lazy" width="800" style="max-width:100%;height:auto" src="{historical[tag]["url"]}" alt="Journal {tag}"></figure>'
        write(prefix,tag,content)
        gallery = galleries.get(channel)
        for platform in ('ios','android'):
            write(prefix+platform+'/', tag+' · '+platform,
                  install(page,platform,item,latest,gallery if gallery and gallery.tag==tag else None))
        if item == latest.get(channel) and channel in ('stable','beta'):
            write('releases/'+channel+'/',tag,content)
            for platform in ('ios','android'):
                route = platform+'/' + ('beta/' if channel=='beta' else '')
                write(route,tag+' · '+platform,install(page,platform,item,latest,gallery))
    for channel in ('stable','beta'):
        if channel in latest:
            continue
        title = t('Выпуск пока недоступен','Выпуск пакуль недаступны','No published release')
        fallback = intro(title, link('releases/',t(*NAV['releases/']),'button'))
        write('releases/'+channel+'/',title,fallback)
        for platform in ('ios','android'):
            write(platform+'/'+('beta/' if channel=='beta' else ''),title,fallback)
    search = t('Поиск по версии','Пошук па версіі','Search versions')
    empty = t('Ничего не найдено','Нічога не знойдзена','No matches')
    filters = '<select data-channel aria-label="'+t('Канал','Канал','Channel')+'"><option value="">'+t('Все каналы','Усе каналы','All channels')+'</option><option>stable</option><option>beta</option><option>rc</option></select>'
    write('releases/',t(*NAV['releases/']),intro(t(*NAV['releases/']),f'<label>{search} <input type="search" data-filter></label>'+filters+archive+f'<p hidden data-empty>{empty}</p>'))
    channel_choices = '<h2>'+t('Стабильная версия','Стабільная версія','Stable release')+'</h2><div class="actions">'+platforms()+'</div>'
    if 'beta' in latest:
        channel_choices += '<h2>'+t('Бета-версия','Бэта-версія','Beta release')+'</h2><div class="actions">'+link('ios/beta/','iPhone / iPad','button alt')+link('android/beta/','Android','button alt')+'</div>'
    write('install/',t(*NAV['install/']),intro(t(*NAV['install/']),channel_choices))
    albums = ''
    for channel,g in galleries.items():
        shots = ''
        for scene in g.manifest['scenes']:
            for mode in ('light','dark'):
                name = scene_name(page,scene,palette) + ' · ' + (t('Светлый','Светлы','Light') if mode=='light' else t('Тёмный','Цёмны','Dark'))
                src = g.screen(scene,mode,240,False)
                full = g.screen(scene,mode,0,False)
                shots += f'<figure data-search="{name} {channel} {g.tag}"><a data-zoom href="{full}"><img loading="lazy" width="240" height="522" src="{src}" alt="{name}"></a><figcaption>{name}</figcaption></figure>'
        albums += f'<details><summary>{channel} · {g.tag}</summary><div class="shots">{shots}</div></details>'
    search = t('Найти экран','Знайсці экран','Find a screen')
    write('gallery/',t(*NAV['gallery/']),intro(t(*NAV['gallery/']),f'<input type="search" aria-label="{search}" placeholder="{search}" data-filter>{albums}<p data-empty hidden>{empty}</p>'))
    help_links = ''
    for key,(titles,_,_) in GUIDES.items():
        route='help/'+key+'/'
        help_links += row(route,t(*titles))
        write(route,t(*titles),guide(page,key, bool(latest.get("beta"))))
    for key,(titles,_,_) in TOPICS.items():
        route='help/'+key+'/'
        help_links += row(route,t(*titles))
        write(route,t(*titles),help_topic(page,key,galleries['stable']))
    write('help/',t(*NAV['help/']),intro(t(*NAV['help/']),help_links))
    privacy = t('Записи и настройки Journal хранятся на устройстве. Расписание загружается с сайта колледжа, обновления проверяются через GitHub. Сайт сохраняет выбранный язык и оформление в браузере.',
        'Запісы і налады Journal захоўваюцца на прыладзе. Расклад загружаецца з сайта каледжа, абнаўленні правяраюцца праз GitHub. Сайт захоўвае выбраную мову і афармленне ў браўзеры.',
        'Journal stores records and settings on your device. It fetches the timetable from the college and checks GitHub for updates. The website saves language and appearance preferences in your browser.')
    delivery = t('При отправке обращения браузер шифрует сообщение и контакт для разработчика. После подтверждения в GitHub имя аккаунта и факт отправки видны публично. Расшифрованное обращение хранится в закрытом репозитории разработчика.',
        'Пры адпраўцы звароту браўзер шыфруе паведамленне і кантакт для распрацоўшчыка. Пасля пацвярджэння ў GitHub імя акаўнта і факт адпраўкі бачныя публічна. Расшыфраваны зварот захоўваецца ў закрытым рэпазіторыі распрацоўшчыка.',
        'When you send feedback, your browser encrypts the message and contact details for the developer. After you confirm on GitHub, your account name and the fact that you sent a message are public. The developer receives the decrypted message in a private repository.')
    write('privacy/',t(*NAV['privacy/']),intro(t(*NAV['privacy/']),f'<p>{privacy}</p><h2>{t(*NAV["feedback/"])}</h2><p>{delivery}</p>'))
    write('feedback/',t(*NAV['feedback/']),feedback(page))


def build(inputs, output):
    items = releases(read_json(inputs / 'releases.json'))
    latest = {c:next(r for r in items if r['channel']==c) for c in ('stable','beta') if any(r['channel']==c for r in items)}
    galleries = {c:Gallery(inputs/'screens',c,output) for c in ('stable','beta') if (inputs/'screens/pack'/c/'manifest.json').exists()}
    historical = history(inputs/'screens',items,output,galleries)
    assets = {}
    assets['key']=Path('site/feedback/public-key.txt').read_text().strip()
    fonts = {}
    font_dir = output/'assets/fonts'
    font_dir.mkdir(parents=True,exist_ok=True)
    for font in Path('site/assets/fonts').iterdir():
        name = font.name
        if font.suffix == '.woff2':
            name = f'{font.stem}-{hashlib.sha256(font.read_bytes()).hexdigest()[:12]}.woff2'
            fonts[font.name] = name
        shutil.copyfile(font,font_dir/name)
    for key,src in [('css','site/assets/journal.css'),('js','site/assets/journal.js'),('logo','docs/logo.png'),('feedback',inputs/'feedback.js')]:
        path = Path(src)
        data = path.read_bytes()
        if key == 'css':
            for old,new in fonts.items():
                data = data.replace(('fonts/'+old).encode(),('fonts/'+new).encode())
        hashed = f'assets/{path.stem}-{hashlib.sha256(data).hexdigest()[:12]}{path.suffix}'
        (output/'assets').mkdir(exist_ok=True,parents=True)
        if key == 'logo':
            from PIL import Image
            with Image.open(path) as icon:
                icon.thumbnail((96,96),Image.Resampling.LANCZOS)
                icon.save(output/hashed,optimize=True)
        else:
            (output/hashed).write_bytes(data)
        assets[key]=BASE+hashed
    theme_commit = galleries['stable'].commit
    def theme_asset(path):
        return subprocess.check_output(['git','show',theme_commit+':assets/icons/'+path])
    palette = json.loads(theme_asset('palette.json'))
    icon_dir = output/'icons'/theme_commit
    icon_dir.mkdir(parents=True)
    for item in palette:
        name = item['id']+'.png'
        (icon_dir/name).write_bytes(theme_asset('preview/'+name))
    assets['icons'] = BASE+icon_dir.relative_to(output).as_posix()+'/'
    (output/'ios').mkdir()
    shutil.copyfile('docs/logo.png',output/'ios/icon.png')
    assets['cover']=galleries['stable'].image('mockups/overview.webp',1000)
    for channel,release in latest.items():
        catalog(output,release,galleries.get(channel),inputs)
    snapshot = {'site': subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
                'screenshots': galleries['stable'].ref, 'channels': {}}
    for channel, release in latest.items():
        files = {}
        for platform, ext in [('ios','ipa'),('android','apk')]:
            name = f'Journal-{release["tag"]}-{platform}.{ext}'
            if name in release['assets']:
                files[platform] = release['assets'][name]['browser_download_url']
        snapshot['channels'][channel] = dict(tag=release['tag'],assets=files)
    save(output/'build.json', json.dumps(snapshot,indent=2)+'\n')
    for language in LANGS:
        localized(Page(language,assets),output,items,latest,galleries,palette,historical)
    for route in ('','ios/','android/','install/'):
        save(output/route/'index.html',chooser(route))
    save(output/'404.html', not_found(assets))
    locations = {}
    import re
    for file in output.rglob('*.html'):
        route = BASE + file.relative_to(output).as_posix().removesuffix('index.html')
        for asset_url in set(re.findall(r'(/journal/media/[^" ]+?\.webp)',file.read_text(encoding='utf-8'))):
            locations.setdefault(asset_url, []).append(route)
    entries = [dict(d, pages=sorted(locations.get(d['url'], []))) for g in galleries.values() for d in g.registry.values()]
    entries += [dict(d,pages=sorted(locations.get(d['url'],[]))) for d in historical.values()]
    save(output/'media/sources.json',json.dumps(entries,ensure_ascii=False,indent=2))
    urls = sorted(ORIGIN+BASE+p.parent.relative_to(output).as_posix()+'/' for k in LANGS for p in (output/k).rglob('index.html'))
    save(output/'sitemap.xml','<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">'+''.join(f'<url><loc>{u}</loc></url>' for u in urls)+'</urlset>')


if __name__ == '__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--inputs',type=Path,required=True)
    parser.add_argument('--output',type=Path)
    args=parser.parse_args()
    dest=args.output or Path(mkdtemp(prefix='pages-',dir='build'))
    build(args.inputs,dest)
    print(dest.resolve())
