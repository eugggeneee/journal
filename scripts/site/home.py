"""Главная: обложка, один учебный день, экраны, цвет, первый запуск, новости, установка."""
from html import escape

from gallery_labels import LABELS
from layout import COOKIE, human_date, icon, note_lines, shot

CHAPTERS = [
    ('lesson', 'Найти пару', 'Откройте пару в расписании: предмет, преподаватель, кабинет и задания на одном экране. Загруженные дни работают без интернета.'),
    ('grades', 'Поставить отметку', 'Добавьте отметку к предмету и сразу увидите, как изменился средний балл.'),
    ('absence-quick', 'Отметить пропуск', 'Пропуск ставится у самой пары. Журнал и календарь пропусков лежат отдельно.'),
    ('tasks', 'Вернуться к заданию', 'Срок и пометка остаются рядом с парой. Сделали — отметьте выполненным.'),
]
RAIL = ['home-details', 'schedule-menu', 'whole-day', 'subject', 'grade-journal', 'absence-calendar', 'bell-editor', 'appearance', 'theme-picker', 'data']
FIRST = [
    ('group', 'Выберите группу', 'Journal читает расписание с открытой страницы колледжа.'),
    ('bells-week', 'Проверьте звонки', 'Будни, суббота и сокращённый день настраиваются отдельно.'),
    ('schedule', 'Смотрите день', 'Первый день загрузится сразу, дальше он доступен без сети.'),
]
PHONE_SCENES = [
    ('home-default', 'Главная'),
    ('schedule', 'Расписание'),
    ('grades', 'Отметки'),
    ('absence-quick', 'Пропуски'),
]


def home(page, gallery, palette, stable, beta):
    link = page.link
    ios = f'<a class="btn" href="{page.url("install/?platform=ios")}">{icon("phone")}Скачать для iPhone</a>'
    android = f'<a class="btn ghost" href="{page.url("install/?platform=android")}">{icon("phone")}Скачать для Android</a>'
    light, dark = gallery.shot('home-default', 'light'), gallery.shot('home-default', 'dark')
    pattern = gallery.pattern('home-')
    hero_img = (f'<picture class="mode-pic"><source media="(prefers-color-scheme: dark)" srcset="{dark}">'
                f'<img src="{light}" data-l="{light}" data-d="{dark}" data-themed-home="{pattern}" width="782" height="1568" loading="eager" fetchpriority="high" decoding="async" '
                f'alt="Главный экран Journal в 11:10: идёт вторая пара, до обеда 40 минут"></picture>')
    slides, slide_labels = [], []
    for i, (scene, label) in enumerate(PHONE_SCENES):
        if not gallery.has(f'ios/light/{scene}-framed-light.webp'):
            continue
        framed_l = gallery.screen(scene, 'light', width=420, framed=True)
        framed_d = gallery.screen(scene, 'dark', width=420, framed=True)
        slide_labels.append(label)
        screen = (f'<div class="device-shell"><img class="device-shell-art" src="{page.assets["phone_shell"]}" width="1064" height="1478" alt="">'
                  f'<img class="device-screen" src="{framed_l}" data-l="{framed_l}" data-d="{framed_d}" width="782" height="1568" '
                  f'loading="{"eager" if not slides else "lazy"}" decoding="async" alt="Экран Journal: {label}"></div>')
        slides.append(
            f'<figure class="device-card {"is-active" if not slides else ""}" data-phone-card data-label="{label}" '
            f'aria-hidden="{"false" if not slides else "true"}">{screen}</figure>'
        )
    slide_markup = ''.join(slides)
    dots = ''.join(
        f'<button type="button" class="device-dot {"is-active" if i == 0 else ""}" data-phone-slide="{i}" '
        f'aria-label="Показать экран: {label}" aria-current="{"true" if i == 0 else "false"}"></button>'
        for i, label in enumerate(slide_labels)
    )
    hero = f'''<section class="hero"><div class="wrap"><div class="copy">
<h1 class="in-load">До обеда <span class="n" role="button" tabindex="0" aria-label="Сорок минут. Нажмите, чтобы позвонить">40</span> минут</h1>
<p class="lead in-load d1">Расписание, кабинеты, отметки и задания студента МГТЭК — в одном офлайн‑дневнике.</p>
<div class="actions in-load d2">{ios}{android}</div>
<div class="clock in-load d3" aria-label="Пример из приложения: 11:10, до обеда в 11:50"><time datetime="11:10">11:10</time><b></b><time datetime="11:50">11:50</time></div></div>
<div class="stage in-load d2" data-phone-stage aria-label="Интерактивный просмотр экранов Journal"><div class="blob a"></div><div class="blob b"></div><div class="blob c"></div><div class="cookie" aria-hidden="true">{COOKIE}</div>
<div class="device-scene"><div class="device-carousel" data-phone-carousel tabindex="0" aria-live="polite">{slide_markup}</div>
<div class="device-toolbar"><span class="device-caption" data-phone-caption>{slide_labels[0] if slide_labels else 'Главная'}</span><span class="device-count" data-phone-count>01/{len(slides):02d}</span>
<div class="device-controls"><button class="iconbtn" type="button" data-phone-prev aria-label="Предыдущий экран">{icon("left")}</button><button class="iconbtn" type="button" data-phone-next aria-label="Следующий экран">{icon("right")}</button></div></div>
<div class="device-dots" role="tablist" aria-label="Экраны в hero">{dots}</div></div></div></div></section>'''

    chapters, phones = '', ''
    for i, (scene, title, text) in enumerate(CHAPTERS):
        chapters += (f'<button type="button" class="chapter" role="tab" aria-selected="{"true" if i == 0 else "false"}" data-chapter>'
                     f'<span class="k" aria-hidden="true">{i + 1}</span><h3>{title}</h3><p><span>{text}</span></p></button>')
        phones += f'<div class="phone{"" if i == 0 else " off"}" data-phone>{shot(gallery, scene, title, lazy=True)}</div>'
    day = f'''<section class="sec" id="day"><div class="wrap"><h2 class="rv">Один учебный день</h2>
<div class="story rv" data-story><div class="chapters" role="tablist" aria-label="Эпизоды учебного дня">{chapters}</div><div class="screens">{phones}</div></div></div></section>'''

    figures = ''
    for scene in RAIL:
        if not gallery.has(f'ios/light/{scene}-framed-light.webp'):
            continue
        name = LABELS[scene]
        l, d = gallery.shot(scene, 'light'), gallery.shot(scene, 'dark')
        figures += (f'<figure><a href="{l}" data-zoom data-l="{l}" data-d="{d}" data-label="{name}" aria-label="Увеличить: {name}">'
                    f'<img src="{l}" data-l="{l}" data-d="{d}" width="782" height="1568" loading="lazy" decoding="async" alt="{name}"></a><figcaption>{name}</figcaption></figure>')
    rail = f'''<section class="sec"><div class="wrap"><div class="rail-head rv"><h2>Экраны крупным планом</h2>
<div class="arrows"><button class="iconbtn" type="button" data-rail-prev aria-label="Назад">{icon("left")}</button><button class="iconbtn" type="button" data-rail-next aria-label="Вперёд">{icon("right")}</button></div></div>
<div class="rail rv" data-rail data-zoom-group tabindex="0" aria-label="Экраны Journal, прокручивается по горизонтали">{figures}</div>
<div class="actions">{link("gallery/", "Все экраны приложения", "btn alt")}</div></div></section>'''

    theme = f'''<section class="sec" id="theme"><div class="wrap"><div class="panel pc theme rv"><div>
<h2>Цвет вашего дня</h2><p class="sub" style="margin-top:1rem;color:inherit">Выберите палитру: перекрасятся сайт и экраны телефона. В самом приложении таких палитр двадцать; знак на сайте остаётся стандартным.</p>
<div class="themeline"><img src="{page.assets["logo"]}" width="56" height="56" alt=""><strong data-palette-name>Стандартная</strong></div>
<div class="swatches" data-swatches="compact" aria-label="Популярные палитры"></div>
<div class="theme-actions"><button class="btn sm" type="button" data-random-palette>Случайный цвет</button><button class="iconbtn" type="button" data-reset-palette aria-label="Вернуть стандартную палитру">{icon("reset")}</button></div>
<div class="seg" role="group" aria-label="Режим экрана"><button type="button" data-mode-set="auto" aria-pressed="true">Как в системе</button><button type="button" data-mode-set="light" aria-pressed="false">Светлый</button><button type="button" data-mode-set="dark" aria-pressed="false">Тёмный</button></div></div>
<div class="duo" data-theme-carousel aria-label="Один экран в светлой и тёмной теме"><figure class="duo-card is-active" data-theme-card="light"><img src="{light}" data-themed-home="{pattern.replace("{mode}", "light")}" width="782" height="1568" loading="lazy" alt="Главный экран, светлая тема"><figcaption>Светлая</figcaption></figure>
<figure class="duo-card" data-theme-card="dark"><img src="{dark}" data-themed-home="{pattern.replace("{mode}", "dark")}" width="782" height="1568" loading="lazy" alt="Главный экран, тёмная тема"><figcaption>Тёмная</figcaption></figure></div>
<div class="theme-carousel-tools"><button class="iconbtn" type="button" data-theme-prev aria-label="Показать светлую тему">{icon("left")}</button><div class="theme-dots" role="tablist" aria-label="Светлая и тёмная тема"><button type="button" data-theme-slide="0" aria-label="Светлая тема" aria-current="true"></button><button type="button" data-theme-slide="1" aria-label="Тёмная тема" aria-current="false"></button></div><button class="iconbtn" type="button" data-theme-next aria-label="Показать тёмную тему">{icon("right")}</button></div></div></div></section>'''

    tiles = ''
    for i, (scene, title, text) in enumerate(FIRST, 1):
        tiles += f'<article class="tile" data-launch-step="{i}"><div class="tile-copy"><span class="tile-kicker">Шаг {i:02d}</span><h3>{title}</h3><p>{text}</p></div><div class="shot">{shot(gallery, scene, title)}</div></article>'
    first = f'<section class="sec"><div class="wrap"><h2 class="rv">Первый запуск за минуту</h2><div class="trio rv">{tiles}</div></div></section>'

    if stable:
        bullets = ''.join(f'<li>{escape(x)}</li>' for x in note_lines(stable['notes'], 4))
        news = f'''<section class="sec"><div class="wrap"><div class="panel inv news rv"><div><h2>Что нового</h2><ul lang="ru">{bullets}</ul>
<div class="actions">{link("releases/#" + stable["tag"], "Заметки к выпуску", "btn")}{link("releases/", "Все выпуски", "btn ghost")}{link("install/?channel=beta", "Бета-версия", "btn ghost") if beta else ""}</div></div>
<div><p class="big">{escape(stable["tag"])}</p><p>Вышла {human_date(stable["date"])}</p></div></div></div></section>'''
    else:
        news = f'<section class="sec"><div class="wrap"><h2>Что нового</h2><p class="sub">Стабильных выпусков пока нет.</p>{link("releases/", "Все выпуски", "btn")}</div></section>'

    cta = f'''<section class="sec"><div class="wrap"><div class="panel cta rv"><h2>Поставьте Journal</h2>
<p class="lead" style="margin:1rem auto 0;color:var(--ink2)">Приложение неофициальное и бесплатное. Выберите свой телефон.</p>
<div class="plat"><a href="{page.url("install/?platform=ios")}"><strong>iPhone и iPad</strong><span>AltStore Classic или файл IPA</span></a>
<a href="{page.url("install/?platform=android")}"><strong>Android</strong><span>Файл APK или Obtainium</span></a></div></div></div></section>'''
    return hero + day + rail + theme + first + news + cta
