"""Страница «Экраны»: настоящие кадры приложения по каналам, с поиском и просмотром."""
from html import escape
from PIL import Image

from gallery_labels import CATEGORIES, category, scene_name
from layout import head, icon

POSTERS = (('overview', 'Обложка'), ('day', 'Ход дня'), ('schedule', 'Расписание'), ('journal', 'Отметки и пропуски'))


def pane(page, channel, g, palette):
    scenes = ''
    cats = set()
    for scene in g.manifest['scenes']:
        if not g.has(f'ios/light/{scene}-framed-light.webp'):
            continue
        name = scene_name(scene, palette)
        cat = category(scene, palette)
        cats.add(cat)
        l, d = g.shot(scene, 'light'), g.shot(scene, 'dark')
        scenes += (f'<figure class="shot" id="s-{channel}-{scene}" data-search="{escape(name, quote=True)} {scene} {cat}" data-cat="{cat}">'
                   f'<a href="{l}" data-zoom data-gallery-dark="{d}" data-label="{escape(name, quote=True)}" aria-label="Увеличить: {escape(name, quote=True)}">'
                   f'<img src="{l}" width="1367" height="2757" loading="lazy" decoding="async" alt="{escape(name, quote=True)}"></a>'
                   f'<figcaption>{escape(name)}</figcaption></figure>')
    chips = '<button type="button" class="chip" data-kind="" aria-pressed="true">Все</button>' + ''.join(
        f'<button type="button" class="chip" data-kind="{c}" aria-pressed="false">{c}</button>' for c in CATEGORIES if c in cats)
    posters = ''
    for name, label in POSTERS:
        base = f'mockups/{name}.webp'
        light_variant = f'mockups/{name}-light.webp'
        dark_variant = f'mockups/{name}-dark.webp'
        for_light = light_variant if g.has(light_variant) else base
        for_dark = dark_variant if g.has(dark_variant) else base
        if g.has(for_light):
            # Кэшируем исходный mockup в его реальном размере: это даёт чёткий
            # fullscreen-viewer и при этом обновляется по digest после нового пака.
            l, d = g.image(for_light), g.image(for_dark) if g.has(for_dark) else g.image(for_light)
            first = channel == 'stable' and not posters
            with Image.open(g.root / for_light) as original:
                width, height = original.size
            attrs = f'width="{width}" height="{height}" alt="{label}, фирменный макет Journal"'
            image = (f'<img src="{l}" fetchpriority="high" {attrs}>' if first else
                     f'<template data-poster><img {attrs}></template><noscript><img src="{l}" loading="lazy" {attrs}></noscript>')
            posters += ('<figure class="mock-card">'
                        f'<a href="{l}" style="aspect-ratio:{width}/{height}" data-zoom data-gallery-dark="{d}" data-label="{label}" aria-label="Увеличить: {label}">'
                        f'{image}</a>'
                        f'<figcaption><strong>{label}</strong><small>iPhone · {g.tag}</small></figcaption></figure>')
    return f'''<div data-pane="{channel}" data-zoom-group data-filter-box>
<div class="mocks">{posters}</div>
<div class="finder"><label class="vh" for="gq-{channel}">Найти экран</label><input id="gq-{channel}" type="search" data-filter placeholder="Найти экран: звонки, отметки, тема" autocomplete="off"><span class="num"><b data-count-out>{len(scenes.split("<figure")) - 1}</b> экранов</span></div>
<div class="chips" role="group" aria-label="Раздел" style="margin-bottom:1.6rem">{chips}</div>
<div class="shots">{scenes}</div><p class="empty" data-empty hidden>Такого экрана нет. Попробуйте другое слово.</p></div>'''


def gallery_content(page, galleries, palette, title='Экраны', lead='Настоящие кадры из работающего приложения. Данные группы выдуманные.'):
    names = {'stable': 'Стабильная', 'beta': 'Бета'}
    buttons = ''.join(
        f'<button type="button" role="tab" data-tab="{c}" aria-selected="{"true" if i == 0 else "false"}">{names[c]}, {g.tag}</button>'
        for i, (c, g) in enumerate(galleries.items()))
    panes = ''.join(pane(page, c, g, palette) for c, g in galleries.items())
    modes = ('<div class="seg" role="group" aria-label="Тема кадров"><button type="button" data-mode-set="auto" aria-pressed="true">Как на сайте</button>'
             '<button type="button" data-mode-set="light" aria-pressed="false">Светлые</button><button type="button" data-mode-set="dark" aria-pressed="false">Тёмные</button></div>')
    return (head(title, lead)
            + f'<div class="wrap gallery-shell"><div data-tabs data-param="channel"><div class="tabs"><div class="seg" role="tablist" aria-label="Канал">{buttons}</div>{modes}</div>{panes}</div></div>')


def gallery_page(page, galleries, palette):
    return gallery_content(page, galleries, palette)
