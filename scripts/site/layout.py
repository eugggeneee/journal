"""Общая оболочка страниц Journal: шапка, нижняя навигация, подвал, диалоги."""
import json
import re
from html import escape

from material import BASE, ORIGIN
from shapes import shape_svg, shapes_json

NAV = (
    ('', 'Главная', 'home'),
    ('install/', 'Установка', 'download'),
    ('releases/', 'Выпуски', 'clock'),
    ('help/', 'Помощь', 'help'),
)

ICONS = {
    'home': '<path d="M4 11.5 12 4l8 7.5V19a1 1 0 0 1-1 1h-4.5v-6h-5v6H5a1 1 0 0 1-1-1z"/>',
    'download': '<path d="M12 4v11m0 0-4.5-4.5M12 15l4.5-4.5M5 19.5h14"/>',
    'clock': '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>',
    'help': '<circle cx="12" cy="12" r="8.5"/><path d="M9.6 9.7a2.5 2.5 0 1 1 3.6 2.3c-.8.4-1.2 1-1.2 1.8M12 16.8v.1"/>',
    'search': '<circle cx="11" cy="11" r="6.5"/><path d="m16 16 4 4"/>',
    'palette': '<path d="M12 4a8 8 0 1 0 0 16c1.3 0 1.8-.8 1.8-1.6 0-1.2-1-1.4-1-2.5 0-.9.7-1.4 1.6-1.4H16a4 4 0 0 0 4-4C20 6.9 16.4 4 12 4z"/><circle cx="8" cy="11" r="1"/><circle cx="11" cy="7.8" r="1"/><circle cx="15.2" cy="8.6" r="1"/>',
    'spark': '<path d="m12 3 1.8 6.2L20 11l-6.2 1.8L12 19l-1.8-6.2L4 11l6.2-1.8Z"/>',
    'bell': '<path d="M12 3.8c-1.8 0-3.1 1.3-3.2 3.1-2.2.7-3.7 2.8-3.7 5.3v2.2l-1.4 2.2c-.5.8.1 1.8 1.1 1.8h14.4c1 0 1.6-1 1.1-1.8l-1.4-2.2v-2.2c0-2.5-1.5-4.6-3.7-5.3-.1-1.8-1.4-3.1-3.2-3.1Z"/><path d="M9.5 20.2c.4 1 1.3 1.6 2.5 1.6s2.1-.6 2.5-1.6"/>',
    'left': '<path d="m14.5 5.5-6.5 6.5 6.5 6.5"/>',
    'right': '<path d="m9.5 5.5 6.5 6.5-6.5 6.5"/>',
    'close': '<path d="m6 6 12 12M18 6 6 18"/>',
    'reset': '<path d="M5 8a7.5 7.5 0 1 1 1.4 8.7"/><path d="M5 4v4h4"/>',
    'phone': '<rect x="7" y="3" width="10" height="18" rx="3"/><path d="M11 18h2"/>',
    'apple': '<path d="M16.2 12.6c0-2.2 1.8-3.2 1.9-3.3-1-1.5-2.6-1.7-3.2-1.7-1.4-.1-2.6.8-3.3.8-.7 0-1.700-.8-2.800-.8-1.400 0-2.800.9-3.500 2.100-1.500 2.600-.4 6.400 1.100 8.500.7 1 1.600 2.200 2.700 2.100 1.100 0 1.500-.7 2.800-.7s1.700.7 2.800.7c1.200 0 1.900-1 2.600-2.100.8-1.200 1.100-2.300 1.200-2.400-.1 0-2.300-.9-2.300-3.200zM14.100 6.200c.6-.7 1-1.700.9-2.700-.9 0-1.900.6-2.500 1.300-.5.600-1 1.600-.9 2.600 1 .1 1.900-.5 2.500-1.200z"/>',
    'android': '<path d="M7 9h10v8a1.500 1.500 0 0 1-1.500 1.500h-7A1.500 1.500 0 0 1 7 17zM8.500 5.500 7.300 3.600M15.500 5.500l1.200-1.900M7 9a5 5 0 0 1 10 0"/>',
    'sun': '<circle cx="12" cy="12" r="4"/><path d="M12 3v2M12 19v2M3 12h2M19 12h2M5.600 5.600 7 7M17 17l1.400 1.400M18.400 5.600 17 7M7 17l-1.400 1.400"/>',
    'copy': '<rect x="8" y="8" width="11" height="11" rx="3"/><path d="M16 8V6a2 2 0 0 0-2-2H7a2 2 0 0 0-2 2v7a2 2 0 0 0 2 2h1"/>',
    'pause': '<path d="M8.5 5.5v13M15.5 5.5v13"/>',
    'play': '<path d="M8 5.5v13l10-6.5z"/>',
    'check': '<path d="m5 12.5 4.5 4.5L19 7.5"/>',
    'github': '<path d="M9 19c-4 1.200-4-2-6-2.500m12 4.500v-3.100a2.700 2.700 0 0 0-.8-2.100c2.600-.3 5.300-1.300 5.300-5.700a4.400 4.400 0 0 0-1.200-3.100 4.100 4.100 0 0 0-.1-3.100s-1-.3-3.200 1.200a11 11 0 0 0-5.800 0C6.900 3.900 5.900 4.200 5.900 4.200a4.100 4.100 0 0 0-.1 3.100A4.400 4.400 0 0 0 4.600 10.400c0 4.400 2.700 5.400 5.300 5.700A2.700 2.700 0 0 0 9 18.200V21"/>',
}


def icon(name):
    return f'<svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">{ICONS[name]}</svg>'


COOKIE = shape_svg('cookie', 'shape')


def plural(n, one, few, many):
    n = abs(n)
    if n % 10 == 1 and n % 100 != 11:
        return one
    if 2 <= n % 10 <= 4 and not 12 <= n % 100 <= 14:
        return few
    return many


MONTHS = 'января февраля марта апреля мая июня июля августа сентября октября ноября декабря'.split()


def human_date(iso):
    y, m, d = iso.split('-')
    return f'{int(d)} {MONTHS[int(m) - 1]} {y}'


SUMMARY = 'Неофициальный дневник студента МГТЭК: расписание, отметки, пропуски и задания. Приложение для iPhone и Android.'
# Формы, которые морфят заголовки страниц: большая и малая.
PAGE_ART = {'': ('cookie', 'sunny'), 'install/': ('sunny', 'clover'), 'releases/': ('clover', 'flower'),
            'help/': ('flower', 'burst')}
SHAPE_USE = re.compile(r'data-(?:shape|morph)="([a-z0-9,]+)"')


def ld(data):
    """Структурированные данные для поисковых систем: компактный JSON-LD без закрывающих тегов внутри."""
    body = json.dumps(data, ensure_ascii=False, separators=(',', ':')).replace('</', '<\\/')
    return f'<script type="application/ld+json">{body}</script>'


def used_shapes(content):
    names = set()
    for group in SHAPE_USE.findall(content):
        names.update(group.split(','))
    return sorted(names)


class Page:
    def __init__(self, assets, palette, current_cover=''):
        self.assets = assets
        self.palette = palette
        self.cover = current_cover
        self.app = {}

    def url(self, route=''):
        return BASE + route

    def link(self, route, label, cls=''):
        return f'<a class="{cls}" href="{self.url(route)}">{escape(label)}</a>'

    def palettes_json(self):
        data = [dict(id=p['id'], name=p['name'], seed=p['seed']) for p in self.palette]
        return json.dumps(data, ensure_ascii=False)

    def structured(self, route, title):
        """JSON-LD: приложение и сайт на главной, хлебные крошки на остальных страницах."""
        site = ORIGIN + BASE
        if route == '':
            app = {'@type': 'MobileApplication', 'name': 'Journal', 'inLanguage': 'ru',
                   'description': SUMMARY, 'applicationCategory': 'EducationalApplication',
                   'operatingSystem': 'iOS, Android', 'isAccessibleForFree': True,
                   'url': site, 'downloadUrl': site + 'install/', 'image': ORIGIN + self.assets['logo'],
                   'offers': {'@type': 'Offer', 'price': '0', 'priceCurrency': 'RUB'},
                   'author': {'@type': 'Person', 'name': 'eugggeneee', 'url': 'https://github.com/eugggeneee'}}
            if self.app.get('version'):
                app['softwareVersion'] = self.app['version'].lstrip('v')
            if self.app.get('date'):
                app['datePublished'] = self.app['date']
            return ld({'@context': 'https://schema.org', '@graph': [
                {'@type': 'WebSite', 'name': 'Journal', 'url': site, 'inLanguage': 'ru'}, app]})
        crumbs = [('Journal', site), (title, ORIGIN + self.url(route))]
        return ld({'@context': 'https://schema.org', '@type': 'BreadcrumbList', 'itemListElement': [
            {'@type': 'ListItem', 'position': i, 'name': name, 'item': link} for i, (name, link) in enumerate(crumbs, 1)]})

    def preload(self, route):
        """Главная предзагружает кадр hero для светлой и тёмной системной темы: это кандидат на LCP."""
        if route != '':
            return ''
        a = self.assets
        out = ''
        for mode in ('light', 'dark'):
            media = '(prefers-color-scheme: dark)' if mode == 'dark' else '(prefers-color-scheme: light)'
            out += (f'<link rel="preload" as="image" fetchpriority="high" media="{media}" href="{a["hero_home_" + mode + "_mobile"]}" '
                    f'imagesrcset="{a["hero_home_" + mode + "_mobile"]} 420w, {a["hero_home_" + mode]} 810w" imagesizes="(max-width: 899px) 52vw, 380px">')
        return out

    def html(self, route, title, content, description='', extra_head='', body_class=''):
        description = description or SUMMARY
        missing = route == '404'
        canonical = ORIGIN + self.url(route)
        full_title = 'Journal. Дневник студента МГТЭК' if route == '' else f'{title}. Journal'
        section = route.partition('/')[0] + '/' if route else ''
        pills = ''.join(
            f'<a href="{self.url(r)}"{" aria-current=\"page\"" if r == section else ""}>{label}</a>'
            for r, label, _ in NAV)
        dock = ''.join(
            f'<a href="{self.url(r)}"{" aria-current=\"page\"" if r == section else ""}><span>{icon(i)}</span><b>{label}</b></a>'
            for r, label, i in NAV)
        early = ('<script>(function(){try{var d=document.documentElement,s=localStorage;d.classList.add("js");'
                 'var m=s.getItem("journal-mode");if(m==="light"||m==="dark")d.dataset.mode=m;'
                 'if(s.getItem("journal-motion")==="off")d.dataset.motion="off";'
                 'var p=s.getItem("journal-hue");if(p){p=JSON.parse(p);d.style.setProperty("--h",p.h);d.style.setProperty("--c",p.c);'
                 'if(p.ih!==undefined){d.style.setProperty("--icon-hue",p.ih+"deg");d.style.setProperty("--icon-sat",p.is)}}}catch(e){}})()</script>')
        sheet = f'''<dialog class="sheet" data-sheet aria-labelledby="sheet-title"><div class="grab" data-grab aria-hidden="true"></div><button class="iconbtn close" data-close type="button" aria-label="Закрыть">{icon('close')}</button>
<h2 id="sheet-title">Оформление</h2><p class="sub">Цвет дня меняет весь сайт: кнопки, формы и кадры приложения. Иконка Journal остаётся точной.</p>
<div class="sheet-group"><p class="label">Цвет</p><div class="sheet-actions"><button class="btn sm" type="button" data-random-palette>Случайный цвет</button><button class="iconbtn reset-palette" type="button" data-reset-palette aria-label="Вернуть стандартное оформление" title="Вернуть стандартное оформление">{icon('reset')}</button></div></div>
<div class="sheet-group"><p class="label" id="mode-label">Тема</p><div class="seg" role="group" aria-labelledby="mode-label"><button type="button" data-mode-set="auto" aria-pressed="true">Как в системе</button><button type="button" data-mode-set="light" aria-pressed="false">Светлая</button><button type="button" data-mode-set="dark" aria-pressed="false">Тёмная</button></div></div>
<div class="sheet-group"><p class="label" id="motion-label">Анимации</p><div class="seg" role="group" aria-labelledby="motion-label"><button type="button" data-motion-set="auto" aria-pressed="true">Включены</button><button type="button" data-motion-set="off" aria-pressed="false">Выключены</button></div></div></dialog>'''
        palette = '<dialog class="palette" data-palette-dialog aria-label="Поиск по сайту"><input type="search" placeholder="Куда перейти? Например, обновление или APK" aria-label="Поиск по сайту" autocomplete="off" enterkeyhint="go"><ul role="listbox" aria-label="Результаты"></ul></dialog>'
        viewer = f'''<dialog class="viewer" data-viewer aria-label="Просмотр снимка"><div class="bar"><span data-count></span><a data-original target="_blank" rel="noopener">Открыть оригинал</a><button class="iconbtn" data-close type="button" aria-label="Закрыть">{icon('close')}</button></div>
<img alt=""><div class="nav2"><button class="iconbtn" type="button" data-step="-1" aria-label="Предыдущий снимок">{icon('left')}</button><span data-label></span><button class="iconbtn" type="button" data-step="1" aria-label="Следующий снимок">{icon('right')}</button></div></dialog>'''
        shapes = used_shapes(content)
        shapes_tag = f'<script type="application/json" id="shapes">{shapes_json(shapes)}</script>' if shapes else ''
        robots = 'noindex' if missing else 'index,follow,max-image-preview:large'
        canon = '' if missing else f'<link rel="canonical" href="{canonical}">'
        social = '' if missing else (
            f'<meta property="og:title" content="{escape(full_title, quote=True)}"><meta property="og:description" content="{escape(description, quote=True)}">'
            f'<meta property="og:type" content="website"><meta property="og:site_name" content="Journal"><meta property="og:locale" content="ru_RU">'
            f'<meta property="og:image" content="{self.cover}"><meta property="og:image:alt" content="Journal на экране телефона"><meta property="og:url" content="{canonical}">'
            f'<meta name="twitter:card" content="summary_large_image"><meta name="twitter:title" content="{escape(full_title, quote=True)}"><meta name="twitter:image" content="{self.cover}">')
        data = '' if missing else self.structured(route, title)
        return f'''<!doctype html><html lang="ru"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover,interactive-widget=resizes-content">
<title>{escape(full_title)}</title><meta name="description" content="{escape(description, quote=True)}">
<meta name="robots" content="{robots}"><meta name="color-scheme" content="light dark">
<meta name="theme-color" media="(prefers-color-scheme: light)" content="#fbf8ff"><meta name="theme-color" media="(prefers-color-scheme: dark)" content="#121318">
<meta name="application-name" content="Journal"><meta name="apple-mobile-web-app-title" content="Journal"><meta name="format-detection" content="telephone=no">
{canon}{social}
<meta name="search-index" content="{self.assets['search']}">{extra_head}
<link rel="manifest" href="{self.url('manifest.webmanifest')}">
<link rel="preconnect" href="https://raw.githubusercontent.com" crossorigin>
<link rel="icon" type="image/png" sizes="256x256" href="{self.assets['logo']}"><link rel="shortcut icon" type="image/png" href="{self.assets['logo']}"><link rel="apple-touch-icon" sizes="256x256" href="{self.assets['logo']}">
<link rel="preload" href="{self.assets['font_display']}" as="font" type="font/woff2" crossorigin>
{self.preload(route)}<link rel="stylesheet" href="{self.assets['css']}">{early}
<script type="application/json" id="palettes">{self.palettes_json()}</script>{shapes_tag}{data}
<script defer src="{self.assets['js']}"></script></head><body class="{body_class}">
<a class="skip" href="#main">К содержанию</a>
<header class="top"><a class="brand" href="{self.url()}" aria-label="Journal, на главную"><span class="brand-mark"><img src="{self.assets['logo_decorative']}" fetchpriority="low" width="256" height="256" alt="" aria-hidden="true"></span>Journal</a>
<nav class="pill" aria-label="Разделы">{pills}</nav>
<div class="tools"><button class="iconbtn wide" type="button" data-open-palette aria-label="Поиск по сайту" aria-keyshortcuts="/">{icon('search')}<kbd>/</kbd></button><button class="iconbtn" type="button" data-open-sheet aria-label="Оформление: цвет, тема, анимации">{icon('palette')}</button></div></header>
<nav class="dock" aria-label="Разделы">{dock}</nav>
<main id="main" tabindex="-1">{content}</main>
{self.footer()}{sheet}{palette}{viewer}
</body></html>'''

    def footer(self):
        links = ''.join(f'<a href="{self.url(r)}">{label}</a>' for r, label, _ in NAV)
        links += (f'<a href="{self.url("help/#privacy")}">Приватность</a>'
                  f'<a href="{self.url("help/#feedback")}">Написать разработчику</a>'
                  '<a href="https://github.com/eugggeneee/journal">Исходный код</a>')
        return f'''<footer class="foot"><div class="wrap"><p class="word" aria-hidden="true">Journal</p>
<nav aria-label="Ссылки внизу страницы">{links}</nav>
<p>Journal не связан с колледжем. Приложение читает расписание с открытой страницы МГТЭК и хранит записи только на вашем телефоне.</p></div></footer>'''

    def write(self, output, route, title, content, description='', extra_head=''):
        dest = output / route / 'index.html'
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(self.html(route, title, content, description, extra_head), encoding='utf-8')


def head(title, lead, art=('sunny', 'cookie')):
    """Заголовок внутренней страницы: крупное название и две формы, которые морфят друг в друга."""
    big, small = art
    forms = (shape_svg(big, 'shape head-shape big', f'{big},{small},clover,flower')
             + shape_svg(small, 'shape head-shape small', f'{small},{big},burst,softburst'))
    return (f'<section class="page-head"><div class="wrap"><div class="head-art" aria-hidden="true">{forms}</div>'
            f'<h1>{escape(title)}</h1><p class="lead">{escape(lead)}</p></div></section>')


def stub(target, hash_default=''):
    """Страница-перенаправление для старых адресов: сохраняет query и якорь."""
    full = BASE + target
    return f'''<!doctype html><html lang="ru"><head><meta charset="utf-8"><meta name="robots" content="noindex">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Journal</title><link rel="canonical" href="{ORIGIN}{full}">
<noscript><meta http-equiv="refresh" content="0;url={full}{hash_default}"></noscript></head><body>
<p><a href="{full}{hash_default}">Перейти на новую страницу Journal</a></p>
<script>var t={json.dumps(full)},s=location.search.slice(1);if(s)t+=(t.indexOf("?")>-1?"&":"?")+s;location.replace(t+(location.hash||{json.dumps(hash_default)}))</script></body></html>'''


def shot(gallery, scene, alt, lazy=True, extra=''):
    """Кадр в рамке iPhone: светлый и тёмный варианты, адреса абсолютные."""
    light, dark = gallery.shot(scene, 'light'), gallery.shot(scene, 'dark')
    loading = 'loading="lazy" decoding="async"' if lazy else 'fetchpriority="high" decoding="async"'
    return (f'<img src="{light}" data-l="{light}" data-d="{dark}" width="1367" height="2757" '
            f'alt="{escape(alt, quote=True)}" {loading}{extra}>')


def note_lines(notes, limit=0):
    lines = [line.lstrip('-*• ').strip() for line in notes.splitlines()]
    lines = [line for line in lines if line and not line.startswith('#')]
    return lines[:limit] if limit else lines
