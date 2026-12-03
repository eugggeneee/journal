"""Общая разметка и локализованные адреса страниц Journal."""
from html import escape
from pathlib import Path
import qrcode

from material import BASE, ORIGIN

LANGS = {'ru': ('ru', 'Русский'), 'bel': ('be', 'Беларуская'), 'en': ('en', 'English')}
NAV = {
    'install/': ('Установка', 'Усталяванне', 'Install'),
    'releases/': ('Выпуски', 'Выпускі', 'Releases'),
    'gallery/': ('Галерея', 'Галерэя', 'Gallery'),
    'help/': ('Помощь', 'Дапамога', 'Help'),
    'feedback/': ('Обратная связь', 'Зваротная сувязь', 'Feedback'),
    'privacy/': ('Конфиденциальность', 'Прыватнасць', 'Privacy'),
}


class Page:
    def __init__(self, language, assets):
        self.language = language
        self.code = LANGS[language][0]
        self.index = list(LANGS).index(language)
        self.assets = assets

    def t(self, ru, bel, en):
        return (ru, bel, en)[self.index]

    def url(self, route):
        return BASE + self.language + '/' + route

    def link(self, route, label, cls=''):
        return f'<a class="{cls}" href="{self.url(route)}">{escape(label)}</a>'

    def languages(self, route):
        return ' '.join(f'<a data-language="{key}" lang="{code}" hreflang="{code}" '
                        f'href="{BASE}{key}/{route}"' + (' aria-current="true"' if key == self.language else '')
                        + f'>{name}</a>' for key, (code, name) in LANGS.items())

    def html(self, route, title, content, description=''):
        description = description or self.t('Расписание, отметки и задания студента МГТЭК.',
            'Расклад, адзнакі і заданні навучэнца МГТЭК.', 'Timetable, grades and assignments for MGTK students.')
        nav = ''.join(self.link(k, self.t(*v)) for k, v in NAV.items())
        switch = self.languages(route)
        canonical = ORIGIN + self.url(route)
        alternates = ''.join(f'<link rel="alternate" hreflang="{code}" href="{ORIGIN}{BASE}{k}/{route}">'
                             for k, (code, _) in LANGS.items())
        logo = f'<img src="{self.assets["logo"]}" width="36" height="36" alt=""> Journal'
        section = route.partition('/')[0]+'/'
        current = (self.t(*NAV[section]) if section in NAV else self.t(*NAV['install/']) if section in ('ios/','android/') else self.t('Главная','Галоўная','Home'))
        theme = self.t('Оформление', 'Афармленне', 'Appearance')
        mode = ''.join(f'<option value="{v}">{label}</option>' for v, label in zip(
            ('auto','light','dark'), self.t(('Системное','Светлое','Тёмное'),
            ('Сістэмнае','Светлае','Цёмнае'),('System','Light','Dark'))))
        return f'''<!doctype html><html lang="{self.code}"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<title>{escape(title)} · Journal</title><meta name="description" content="{escape(description, quote=True)}">
<link rel="canonical" href="{canonical}">{alternates}<meta property="og:title" content="{escape(title, quote=True)} · Journal">
<meta property="og:image" content="{ORIGIN}{self.assets['cover']}"><meta property="og:url" content="{canonical}">
<link rel="icon" href="{self.assets['logo']}"><link rel="stylesheet" href="{self.assets['css']}">
<script defer src="{self.assets['js']}"></script></head><body>
<a class="skip" href="#main">{self.t('К содержанию','Да зместу','Skip to content')}</a>
<header><a class="brand" href="{self.url('')}">{logo}</a><nav>{nav}</nav>
<details class="language"><summary>{self.language.upper()}</summary><div>{switch}</div></details>
<details class="mobilemenu"><summary>{self.t('Меню','Меню','Menu')}<span class="section-name"> · {current}</span></summary><div>{nav}{switch}</div></details></header>
<main id="main">{content}</main>
<dialog data-viewer aria-label="{self.t('Просмотр снимка','Прагляд здымка','Screenshot viewer')}"><form method="dialog"><button autofocus>{self.t('Закрыть','Закрыць','Close')}</button></form>
<figure><img alt=""><figcaption></figcaption></figure><div class="actions"><button data-step="-1">{self.t('Назад','Назад','Previous')}</button><button data-step="1">{self.t('Далее','Далей','Next')}</button></div></dialog><footer><a class="brand" href="{self.url('')}">{logo}</a>
<nav>{nav}</nav><div class="preferences">{switch}<label>{theme} <select data-mode>{mode}</select></label>
<a href="https://github.com/eugggeneee/journal">GitHub</a></div></footer></body></html>'''

    def write(self, output, route, title, content, description=''):
        dest = output / self.language / route / 'index.html'
        dest.parent.mkdir(parents=True, exist_ok=True)
        if route.startswith(('ios/', 'android/')) or route.endswith(('/ios/', '/android/')):
            url = ORIGIN + self.url(route)
            qrcode.make(url).save(dest.parent/'qr.png')
            for section in ('classic','first','ipa','update'):
                if f'id="{section}"' in content:
                    qrcode.make(url+'#'+section).save(dest.parent/f'qr-{section}.png')
            label = self.t('Открыть на телефоне','Адкрыць на тэлефоне','Open on your phone')
            content += f'''<details class="handoff"><summary>{label}</summary><img src="{self.url(route)}qr.png" width="176" height="176" loading="lazy" alt="QR"><label>{self.t("Адрес страницы","Адрас старонкі","Page URL")} <input readonly id="handoff-url" value="{url}"></label>
<button type="button" data-copy="handoff-url" data-done="{self.t("Скопировано","Скапіявана","Copied")}">{self.t("Скопировать адрес","Скапіяваць адрас","Copy URL")}</button></details>'''
        dest.write_text(self.html(route, title, content, description), encoding='utf-8')


def chooser(route=''):
    links = ''.join(f'<p><a lang="{code}" href="{BASE}{key}/{route}">{name}</a></p>'
                    for key, (code, name) in LANGS.items())
    return f'''<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Journal · Language</title><main><h1>Journal</h1>{links}</main><script>
let selected; try {{selected=localStorage.getItem("journal-language")}} catch {{}}
const choices={{ru:"ru",be:"bel",en:"en"}};
const preferred=(navigator.languages||[navigator.language]).map(x=>choices[x.toLowerCase().split("-")[0]]).find(Boolean);
const lang=["ru","bel","en"].includes(selected)?selected:preferred||"en";
location.replace("{BASE}"+lang+"/{route}"+location.search+location.hash);
</script></html>'''
