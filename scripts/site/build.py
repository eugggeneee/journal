"""Собрать статический сайт из снимка Releases и checkout ветки screenshots."""
import argparse
import hashlib
import json
from html import escape
from pathlib import Path
import shutil
import sys
from tempfile import mkdtemp

from guides import GUIDES, guide
from feedback import feedback
from home import home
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
    app['iconURL'] = source['iconURL'] = ORIGIN + BASE + 'ios/icon.png'
    app['versions'][0]['localizedDescription'] = release['notes']
    if gallery and gallery.tag == tag:
        source['headerURL'] = ORIGIN + gallery.image('mockups/overview.webp', 1000)
        app['screenshotURLs'] = [ORIGIN + gallery.screen(scene, mode, 540, False)
                                 for scene in ['home-default','schedule','grades','absences','tasks']
                                 for mode in ['light','dark']]
    else:
        source.pop('headerURL', None)
    text = json.dumps(source, ensure_ascii=False, indent=2) + '\n'
    save(output / 'ios' / (channel+'.json'), text)
    if channel == 'stable':
        save(output / 'ios/source.json', text)


def localized(page, output, items, latest, galleries, palette):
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
          home(page,galleries['stable'],palette,latest['stable'],latest.get('beta')))
    archive = ''
    for item in items:
        tag, channel = item['tag'], item['channel']
        prefix = 'releases/'+tag+'/'
        archive += f'<div data-search="{tag} {channel}">{row(prefix,tag+" · "+item["date"])}</div>'
        label = t('Заметки автора в GitHub','З GitHub · на мове аўтара','From GitHub · original language')
        notes = ''.join(f'<p lang="ru">{escape(line.lstrip("-* "))}</p>' for line in item['notes'].splitlines() if line.strip())
        content = f'<article class="article"><p>{channel} · {item["date"]}</p><h1>Journal {tag}</h1><details open><summary>{label}</summary>{notes}</details><div class="actions">{platforms(prefix)}</div></article>'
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
    search = t('Поиск по версии','Пошук па версіі','Search versions')
    write('releases/',t(*NAV['releases/']),intro(t(*NAV['releases/']),f'<label>{search} <input type="search" data-filter></label>'+archive))
    write('install/',t(*NAV['install/']),intro(t(*NAV['install/']),'<h2>'+t('Стабильная версия','Стабільная версія','Stable release')+'</h2><div class="actions">'+platforms()+'</div><h2>Beta</h2><div class="actions">'+link('ios/beta/','iPhone / iPad','button alt')+link('android/beta/','Android','button alt')+'</div>'))
    albums = ''
    for channel,g in galleries.items():
        shots = ''
        for scene in g.manifest['scenes']:
            for mode in ('light','dark'):
                name = scene+' · '+mode
                src = g.screen(scene,mode,240,False)
                full = g.screen(scene,mode,0,False)
                shots += f'<figure data-search="{name} {channel} {g.tag}"><a href="{full}"><img loading="lazy" width="240" height="522" src="{src}" alt="{name}"></a><figcaption>{name}</figcaption></figure>'
        albums += f'<details><summary>{channel} · {g.tag}</summary><div class="shots">{shots}</div></details>'
    write('gallery/',t(*NAV['gallery/']),intro(t(*NAV['gallery/']),f'<input type="search" aria-label="{search}" data-filter>{albums}'))
    help_links = ''
    for key,(titles,_,_) in GUIDES.items():
        route='help/'+key+'/'
        help_links += row(route,t(*titles))
        write(route,t(*titles),guide(page,key))
    write('help/',t(*NAV['help/']),intro(t(*NAV['help/']),help_links))
    privacy = t('Записи и настройки Journal хранятся на устройстве. Расписание загружается с сайта колледжа, обновления проверяются через GitHub. Сайт сохраняет выбранный язык и оформление в браузере.',
        'Запісы і налады Journal захоўваюцца на прыладзе. Расклад загружаецца з сайта каледжа, абнаўленні правяраюцца праз GitHub. Сайт захоўвае выбраную мову і афармленне ў браўзеры.',
        'Journal stores records and settings on your device. It fetches the timetable from the college and checks GitHub for updates. The website saves language and appearance preferences in your browser.')
    write('privacy/',t(*NAV['privacy/']),intro(t(*NAV['privacy/']),f'<p>{privacy}</p>'))
    write('feedback/',t(*NAV['feedback/']),feedback(page))


def build(inputs, output):
    items = releases(read_json(inputs / 'releases.json'))
    latest = {c:next(r for r in items if r['channel']==c) for c in ('stable','beta') if any(r['channel']==c for r in items)}
    galleries = {c:Gallery(inputs/'screens',c,output) for c in latest if (inputs/'screens/pack'/c/'manifest.json').exists()}
    assets = {}
    assets['key']=Path('site/feedback/public-key.txt').read_text().strip()
    for key,src in [('css','site/assets/journal.css'),('js','site/assets/journal.js'),('logo','docs/logo.png'),('feedback',inputs/'feedback.js')]:
        path = Path(src)
        hashed = f'assets/{path.stem}-{hashlib.sha256(path.read_bytes()).hexdigest()[:12]}{path.suffix}'
        (output/'assets').mkdir(exist_ok=True,parents=True)
        shutil.copyfile(path,output/hashed)
        assets[key]=BASE+hashed
    shutil.copytree('site/assets/fonts',output/'assets/fonts')
    shutil.copytree('assets/icons/preview',output/'icons')
    (output/'ios').mkdir()
    shutil.copyfile('docs/logo.png',output/'ios/icon.png')
    assets['cover']=galleries['stable'].image('mockups/overview.webp',1000)
    for channel,release in latest.items():
        catalog(output,release,galleries.get(channel),inputs)
    palette=read_json(Path('assets/icons/palette.json'))
    for language in LANGS:
        localized(Page(language,assets),output,items,latest,galleries,palette)
    for route in ('','ios/','android/','install/'):
        save(output/route/'index.html',chooser(route))
    save(output/'404.html', '<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>404 · Journal</title><link rel="stylesheet" href="'+assets['css']+'"><main class="intro"><h1>404</h1><p>Страница не найдена · Старонка не знойдзена · Page not found</p>'+''.join(f'<p><a href="{BASE}{k}/">{v[1]} → Journal</a></p>' for k,v in LANGS.items())+'</main>')
    entries = [d for g in galleries.values() for d in g.registry.values()]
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
