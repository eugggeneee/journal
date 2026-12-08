"""Собрать четыре канонические страницы Journal и технические ресурсы Pages.

Сайт состоит из главной, установки, выпусков, помощи и 404. Страницы релизов,
языковые маршруты и legacy-обёртки намеренно не генерируются. Кадры приложения подключаются
абсолютными адресами ветки screenshots.
"""
import argparse
import hashlib
import json
import re
import shutil
import subprocess
import sys
from io import BytesIO
from pathlib import Path
from tempfile import mkdtemp

from PIL import Image

from archive import archive_page
from catalog_media import attach
from guides import GUIDES, TOPICS
from help_pages import help_page, not_found
from history import history
from home import home
from install import install_page
from layout import NAV, Page
from material import BASE, ORIGIN, RAW, Gallery, read_json, releases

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


def build(inputs, output):
    items = releases(read_json(inputs / 'releases.json'))
    latest = {c: next(r for r in items if r['channel'] == c) for c in ('stable', 'beta') if any(r['channel'] == c for r in items)}
    galleries = {c: Gallery(inputs / 'screens', c, output) for c in ('stable', 'beta') if (inputs / 'screens/pack' / c / 'manifest.json').exists()}
    historical = history(inputs / 'screens', items, output, galleries)
    palette = read_json(Path('assets/icons/palette.json'))
    assets = {'key': Path('site/feedback/public-key.txt').read_text().strip()}
    fonts = {}
    font_dir = output / 'assets/fonts'
    font_dir.mkdir(parents=True, exist_ok=True)
    for font in Path('site/assets/fonts').iterdir():
        name = font.name
        if font.suffix in ('.woff', '.woff2'):
            name = f'{font.stem}-{hashlib.sha256(font.read_bytes()).hexdigest()[:12]}{font.suffix}'
            fonts[font.name] = name
        shutil.copyfile(font, font_dir / name)
    (output / 'assets').mkdir(exist_ok=True, parents=True)
    # Внешние поверхности используют точные референсные варианты иконки;
    # нативные рендеры остаются отдельными ресурсами установленного приложения.
    for key, src in [('css', 'site/assets/journal.css'), ('js', 'site/assets/journal.js'), ('logo', 'docs/logo.png'), ('logo_dark', 'docs/logo-dark.png'), ('logo_decorative', 'docs/design/icon-variants/journal-decorative.png'), ('logo_decorative_dark', 'docs/design/icon-variants/journal-decorative-dark.png'), ('feedback', inputs / 'feedback.js')]:
        path = Path(src)
        data = path.read_bytes()
        if key in ('logo', 'logo_dark'):
            # Favicon and touch icon are rendered at small physical sizes.
            # Keep the exact source artwork while avoiding a 1024px PNG on
            # every page's critical request path.
            with Image.open(BytesIO(data)) as image:
                resized = image.convert('RGBA').resize((256, 256), Image.Resampling.LANCZOS)
                encoded = BytesIO()
                resized.save(encoded, format='PNG', optimize=True)
                data = encoded.getvalue()
        if key == 'css':
            for old, new in fonts.items():
                data = data.replace(f'fonts/{old})'.encode(), f'fonts/{new})'.encode())
        hashed = f'assets/{path.stem}-{hashlib.sha256(data).hexdigest()[:12]}{path.suffix}'
        (output / hashed).write_bytes(data)
        assets[key] = BASE + hashed
    assets['font_display'] = BASE + 'assets/fonts/' + fonts['montserrat.woff2']
    # Значки для манифеста: Android берёт их при добавлении ссылки на экран.
    manifest_icons = []
    with Image.open('docs/logo.png') as source_icon:
        for size in (192, 512):
            encoded = BytesIO()
            source_icon.convert('RGBA').resize((size, size), Image.Resampling.LANCZOS).save(encoded, format='PNG', optimize=True)
            body = encoded.getvalue()
            name = f'assets/icon-{size}-{hashlib.sha256(body).hexdigest()[:12]}.png'
            (output / name).write_bytes(body)
            manifest_icons.append({'src': BASE + name, 'sizes': f'{size}x{size}', 'type': 'image/png', 'purpose': 'any'})
    save(output / 'manifest.webmanifest', json.dumps({
        'name': 'Journal. Дневник студента МГТЭК', 'short_name': 'Journal', 'lang': 'ru', 'dir': 'ltr',
        'description': 'Неофициальный дневник студента МГТЭК: расписание, отметки, пропуски и задания.',
        'id': BASE, 'start_url': BASE, 'scope': BASE, 'display': 'browser',
        'background_color': '#fbf8ff', 'theme_color': '#fbf8ff', 'icons': manifest_icons}, ensure_ascii=False, indent=2) + '\n')
    shutil.copytree('assets/icons/preview', output / 'icons')
    (output / 'ios').mkdir(exist_ok=True)
    shutil.copyfile('docs/logo.png', output / 'ios/icon.png')
    stable_gallery = galleries['stable']
    # Первый кадр hero хранится локально в Pages-артефакте. Это сохраняет
    # автоматическое обновление из ветки screenshots и не делает LCP зависимым
    # от холодного запроса к raw.githubusercontent.com.
    for mode in ('light', 'dark'):
        for width, key_suffix in ((810, ''), (420, '_mobile')):
            resized_url = stable_gallery.screen('home-default', mode, width)
            data = (output / resized_url.removeprefix(BASE)).read_bytes()
            hashed = f'assets/hero-home-{mode}{key_suffix}-{hashlib.sha256(data).hexdigest()[:12]}.webp'
            (output / hashed).write_bytes(data)
            assets[f'hero_home_{mode}{key_suffix}'] = BASE + hashed
    cover = stable_gallery.url('mockups/overview.webp')
    for channel, release in latest.items():
        catalog(output, release, galleries.get(channel), inputs)

    snapshot = {'site': subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip(),
                'screenshots': stable_gallery.ref, 'channels': {}}
    for channel, release in latest.items():
        files = {}
        for platform, ext in [('ios', 'ipa'), ('android', 'apk')]:
            name = f'Journal-{release["tag"]}-{platform}.{ext}'
            if name in release['assets']:
                files[platform] = release['assets'][name]['browser_download_url']
        snapshot['channels'][channel] = dict(tag=release['tag'], assets=files)
    save(output / 'build.json', json.dumps(snapshot, indent=2) + '\n')

    qr_names = {}
    try:
        import qrcode
    except ImportError:
        qrcode = None
    if qrcode:
        for platform in ('ios', 'android'):
            for channel in latest:
                url = f'{ORIGIN}{BASE}install/?platform={platform}&channel={channel}'
                (output / 'install').mkdir(exist_ok=True)
                qrcode.make(url, box_size=6, border=2).save(output / 'install' / f'qr-{platform}-{channel}.png')
                qr_names[platform, channel] = f'{BASE}install/qr-{platform}-{channel}.png'

    # индекс поиска для командной палитры
    index = [dict(t=label, u=BASE + route, k='Страница') for route, label, _ in NAV]
    index += [dict(t=f'Установка на {name}', u=f'{BASE}install/?platform={p}', k='Установка') for p, name in (('ios', 'iPhone'), ('android', 'Android'))]
    index += [dict(t='Бета-версия', u=f'{BASE}install/?channel=beta', k='Установка')] if 'beta' in latest else []
    for key, g in GUIDES.items():
        index.append(dict(t=f'AltStore Classic, {g["title"]}', u=f'{BASE}install/?platform=ios#{key}', k='Инструкция'))
    index += [dict(t='Установка APK', u=f'{BASE}install/?platform=android#apk-guide', k='Инструкция'),
              dict(t='Obtainium: обновления на Android', u=f'{BASE}install/?platform=android#obtainium-guide', k='Инструкция'),
              dict(t='Написать разработчику', u=f'{BASE}help/#feedback', k='Помощь'),
              dict(t='Приватность', u=f'{BASE}help/#privacy', k='Помощь'),
              dict(t='Цвет и палитры Journal', u=f'{BASE}#theme', k='Главная')]
    index += [dict(t=title, u=f'{BASE}help/#{slug}', k='Помощь') for slug, title, _, _ in TOPICS]
    index += [dict(t=f'{it["tag"]}', u=f'{BASE}releases/#{it["tag"]}', k='Выпуск') for it in items]
    body = json.dumps(index, ensure_ascii=False, separators=(',', ':')).encode()
    hashed = f'assets/search-{hashlib.sha256(body).hexdigest()[:12]}.json'
    (output / hashed).write_bytes(body)
    assets['search'] = BASE + hashed

    page = Page(assets, palette, cover)
    if latest.get('stable'):
        page.app = {'version': latest['stable']['tag'], 'date': latest['stable']['date']}
    covers = {tag: d['url'] for tag, d in historical.items()}
    for g in galleries.values():
        covers[g.tag] = g.url('mockups/overview.webp')
    feedback_head = f'<meta name="feedback-src" content="{assets["feedback"]}">'
    page.write(output, '', 'Дневник студента МГТЭК', home(page, stable_gallery, palette, latest.get('stable'), latest.get('beta')))
    page.write(output, 'releases/', 'Выпуски', archive_page(page, items, latest, covers), 'Все версии Journal: стабильные, беты и кандидаты в релиз.')
    page.write(output, 'install/', 'Установка', install_page(page, latest, qr_names), 'Как установить Journal на iPhone и Android: AltStore Classic, IPA, APK и Obtainium.')
    page.write(output, 'help/', 'Помощь', help_page(page, stable_gallery, assets['key']), 'Ответы на вопросы, связь с разработчиком и приватность.', extra_head=feedback_head)
    save(output / '404.html', not_found(page))

    locations = {}
    for file in output.rglob('*.html'):
        route = BASE + file.relative_to(output).as_posix().removesuffix('index.html')
        for asset_url in set(re.findall(r'(https://raw\.githubusercontent\.com/[^" ]+?\.webp)', file.read_text(encoding='utf-8'))):
            locations.setdefault(asset_url, []).append(route)
    entries = [dict(d, pages=sorted(locations.get(d['url'], []))) for g in galleries.values() for (_, variant), d in g.registry.items() if variant in ('raw', 0)]
    entries += [dict(d, pages=sorted(locations.get(d['url'], []))) for d in historical.values()]
    save(output / 'media/sources.json', json.dumps(entries, ensure_ascii=False, indent=2))
    urls = [ORIGIN + BASE + route for route, _, _ in NAV]
    save(output / 'sitemap.xml', '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">' + ''.join(f'<url><loc>{u}</loc></url>' for u in urls) + '</urlset>')
    save(output / 'robots.txt', f'User-agent: *\nAllow: /\nSitemap: {ORIGIN}{BASE}sitemap.xml\n')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--inputs', type=Path, required=True)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    dest = args.output or Path(mkdtemp(prefix='pages-', dir='build'))
    build(args.inputs, dest)
    print(dest.resolve())
