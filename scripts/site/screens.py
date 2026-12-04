"""Страница «Экраны»: настоящие кадры приложения по каналам, с поиском и просмотром."""
from html import escape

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
                   f'<a href="{l}" data-zoom data-l="{l}" data-d="{d}" data-label="{escape(name, quote=True)}" aria-label="Увеличить: {escape(name, quote=True)}">'
                   f'<img src="{l}" data-l="{l}" data-d="{d}" width="782" height="1568" loading="lazy" decoding="async" alt="{escape(name, quote=True)}"></a>'
                   f'<figcaption>{escape(name)}</figcaption></figure>')
    chips = '<button type="button" class="chip" data-kind="" aria-pressed="true">Все</button>' + ''.join(
        f'<button type="button" class="chip" data-kind="{c}" aria-pressed="false">{c}</button>' for c in CATEGORIES if c in cats)
    posters = ''
    for index, (name, label) in enumerate(POSTERS, 1):
        for_light, for_dark = f'mockups/{name}.webp', f'mockups/{name}-dark.webp'
        if g.has(for_light):
            # Кэшируем исходный mockup в его реальном размере: это даёт чёткий
            # fullscreen-viewer и при этом обновляется по digest после нового пака.
            l, d = g.image(for_light, 1800), g.image(for_dark, 1800) if g.has(for_dark) else g.image(for_light, 1800)
            posters += (f'<figure class="mock-card"><span class="mock-index" aria-hidden="true">{index:02d}</span>'
                        f'<a href="{l}" data-zoom data-l="{l}" data-d="{d}" data-label="{label}" aria-label="Увеличить: {label}">'
                        f'<img src="{l}" data-l="{l}" data-d="{d}" loading="lazy" width="1800" height="1200" alt="{label}, фирменный макет Journal"></a>'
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
    intro = '<div class="gallery-intro"><p class="eyebrow">Настоящий интерфейс</p><h2>Сначала почувствуйте ритм Journal</h2><p class="sub">Кадры сняты в рабочем приложении. Выберите канал, тему и нужный раздел — без декоративных заменителей продукта.</p></div>'
    return (head(title, lead)
            + f'<div class="wrap gallery-shell">{intro}<div data-tabs data-param="channel"><div class="tabs"><div class="seg" role="tablist" aria-label="Канал">{buttons}</div>{modes}</div>{panes}</div></div>')


def gallery_page(page, galleries, palette):
    return gallery_content(page, galleries, palette)
