"""Главная: обложка, один учебный день, кадры приложения, цвет, первый запуск, новости, установка."""
from html import escape

from gallery_labels import LABELS
from layout import human_date, icon, note_lines, shot
from shapes import shape_svg

CHAPTERS = [
    ('lesson', 'Найти пару', 'Откройте пару в расписании: предмет, преподаватель, кабинет и задания на одном экране. Загруженные дни работают без интернета.', 'cookie'),
    ('grades', 'Поставить отметку', 'Добавьте отметку к предмету и сразу увидите, как изменился средний балл.', 'sunny'),
    ('absence-quick', 'Отметить пропуск', 'Пропуск ставится у самой пары. Журнал и календарь пропусков лежат отдельно.', 'clover'),
    ('tasks', 'Вернуться к заданию', 'Срок и пометка остаются рядом с парой. Сделали — отметьте выполненным.', 'flower'),
]
RAIL = ['home-details', 'schedule-menu', 'whole-day', 'subject', 'grade-journal', 'absence-calendar', 'bell-editor', 'appearance', 'theme-picker', 'data']
FIRST = [
    ('group', 'Выберите группу', 'Journal читает расписание с открытой страницы колледжа.'),
    ('bells-week', 'Проверьте звонки', 'Будни, суббота и сокращённый день настраиваются отдельно.'),
    ('schedule', 'Смотрите день', 'Первый день загрузится сразу, дальше он доступен без сети.'),
]
HERO_SIZES = '(max-width: 899px) 52vw, 380px'
HERO_LABEL = 'Главный экран Journal: сейчас идёт вторая пара, до обеда 40 минут, следующая пара в 12:20.'


def hero(page, gallery):
    """Обложка: заголовок, два способа установки и иллюстрация из настоящего кадра и трёх живых форм."""
    a = page.assets
    pattern = gallery.pattern('home-')

    def srcset(mode):
        return f'{a["hero_home_" + mode + "_mobile"]} 420w, {a["hero_home_" + mode]} 810w'

    phone = (f'<picture class="phone-pic mode-pic" data-hero-pic data-srcset-l="{srcset("light")}" data-srcset-d="{srcset("dark")}" '
             f'data-default-l="{srcset("light")}" data-default-d="{srcset("dark")}" data-themed="{pattern}">'
             f'<source media="(prefers-color-scheme: dark)" srcset="{srcset("dark")}" sizes="{HERO_SIZES}">'
             f'<img src="{a["hero_home_light_mobile"]}" srcset="{srcset("light")}" sizes="{HERO_SIZES}" width="810" height="1633" '
             'fetchpriority="high" decoding="async" alt=""></picture>')
    app_icon = (f'<picture class="app-icon mode-pic" aria-hidden="true"><source media="(prefers-color-scheme: dark)" srcset="{a["logo_decorative_dark"]}">'
                f'<img src="{a["logo_decorative"]}" data-l="{a["logo_decorative"]}" data-d="{a["logo_decorative_dark"]}" width="256" height="256" alt=""></picture>')
    ios = f'<a class="btn" href="{page.url("install/?platform=ios")}">{icon("phone")}Скачать для iPhone</a>'
    android = f'<a class="btn tonal" href="{page.url("install/?platform=android")}">{icon("phone")}Скачать для Android</a>'
    return f'''<section class="hero"><div class="wrap"><div class="copy">
<h1><span class="w" style="--i:0">До обеда</span> <span class="w" style="--i:1"><span class="n" role="button" tabindex="0" aria-label="40. Нажмите, чтобы позвонить">40</span></span> <span class="w" style="--i:2">минут</span></h1>
<p class="lead in-load d1">Расписание, кабинеты, отметки и задания студента МГТЭК — в одном офлайн‑дневнике.</p>
<div class="actions in-load d2">{ios}{android}</div>
<div class="clock in-load d3" role="img" aria-label="Пример из приложения: 11:10, до обеда в 11:50, остаётся 40 минут"><time datetime="11:10">11:10</time><span class="wave" aria-hidden="true"><i></i></span><time datetime="11:50">11:50</time></div></div>
<div class="stage"><div class="art" role="img" aria-label="{HERO_LABEL}" data-hero-art>
{shape_svg("cookie", "shape blob blob-a", "cookie,sunny,clover,flower")}{shape_svg("softburst", "shape blob blob-b", "softburst,flower,burst,cookie12")}{shape_svg("clover", "shape blob blob-c", "clover,cookie,sunny,pentagon")}
<div class="phone">{phone}</div>{app_icon}
<div class="chip-next"><span class="chip-ico">{icon("bell")}</span><span class="chip-copy"><small>Следующая пара</small><strong>12:20</strong></span></div></div>
<button class="iconbtn pause" type="button" data-motion-toggle aria-pressed="false" aria-label="Остановить анимацию" data-on="Остановить анимацию" data-off="Включить анимацию"><span data-icon-pause>{icon("pause")}</span><span data-icon-play hidden>{icon("play")}</span></button></div></div></section>'''


def home(page, gallery, palette, stable, beta):
    link = page.link
    light, dark = gallery.shot('home-default', 'light'), gallery.shot('home-default', 'dark')
    pattern = gallery.pattern('home-')

    chapters, phones = '', ''
    for i, (scene, title, text, form) in enumerate(CHAPTERS):
        chapters += (f'<button type="button" class="chapter" role="tab" id="chapter-{i}" aria-controls="screens" aria-selected="{"true" if i == 0 else "false"}" data-chapter data-form="{form}">'
                     f'<span class="k" aria-hidden="true">{shape_svg(form, "shape")}<b>{i + 1}</b></span><h3>{title}</h3><p><span>{text}</span></p></button>')
        phones += f'<div class="phone{"" if i == 0 else " off"}" data-phone>{shot(gallery, scene, title, lazy=True)}</div>'
    day = f'''<section class="sec" id="day"><div class="wrap"><h2>Один учебный день</h2>
<div class="story" data-story><div class="chapters" role="tablist" aria-label="Эпизоды учебного дня">{chapters}</div><div class="screens" id="screens" role="tabpanel" aria-live="polite">{shape_svg("cookie", "shape back", "cookie,sunny,clover,flower")}{phones}</div></div></div></section>'''

    figures = ''
    for scene in RAIL:
        if not gallery.has(f'ios/light/{scene}-framed-light.webp'):
            continue
        name = LABELS[scene]
        l, d = gallery.shot(scene, 'light'), gallery.shot(scene, 'dark')
        figures += (f'<figure><a href="{l}" data-zoom data-l="{l}" data-d="{d}" data-label="{name}" aria-label="Увеличить: {name}">'
                    f'<img src="{l}" data-l="{l}" data-d="{d}" width="1367" height="2757" loading="lazy" decoding="async" alt="{name}"></a></figure>')
    rail = f'''<section class="sec"><div class="wrap"><div class="rail-head"><h2>Экраны крупным планом</h2>
<div class="arrows"><button class="iconbtn" type="button" data-rail-prev aria-label="Назад">{icon("left")}</button><button class="iconbtn" type="button" data-rail-next aria-label="Вперёд">{icon("right")}</button></div></div>
<div class="rail" data-rail data-zoom-group tabindex="0" role="region" aria-label="Экраны Journal, прокручивается по горизонтали">{figures}</div></div></section>'''

    theme = f'''<section class="sec" id="theme"><div class="wrap"><div class="panel pc theme theme-panel is-standard" data-theme-panel><div>
<h2>Цвет вашего дня</h2>
<div class="themeline"><picture class="theme-bell mode-pic" aria-hidden="true"><source media="(prefers-color-scheme: dark)" srcset="{page.assets['logo_dark']}"><img src="{page.assets['logo']}" data-l="{page.assets['logo']}" data-d="{page.assets['logo_dark']}" width="256" height="256" alt="" data-icon-image></picture><strong>Journal</strong></div>
<div class="theme-actions"><button class="btn sm" type="button" data-random-palette>Случайный цвет</button><button class="iconbtn reset-palette" type="button" data-reset-palette aria-label="Вернуть стандартное оформление" title="Вернуть стандартное оформление">{icon("reset")}</button></div>
<div class="seg" role="group" aria-label="Режим экрана"><button type="button" data-mode-set="auto" aria-pressed="true">Как в системе</button><button type="button" data-mode-set="light" aria-pressed="false">Светлый</button><button type="button" data-mode-set="dark" aria-pressed="false">Тёмный</button></div></div>
<div class="duo" data-theme-carousel aria-label="Один экран в светлой и тёмной теме"><figure class="duo-card is-active" data-theme-card="light"><img src="{light}" data-themed-home="{pattern.replace("{mode}", "light")}" width="1367" height="2757" loading="lazy" decoding="async" alt="Главный экран, светлая тема"></figure>
<figure class="duo-card" data-theme-card="dark"><img src="{dark}" data-themed-home="{pattern.replace("{mode}", "dark")}" width="1367" height="2759" loading="lazy" decoding="async" alt="Главный экран, тёмная тема"></figure></div>
</div></div></section>'''

    tiles = ''
    for i, (scene, title, text) in enumerate(FIRST, 1):
        tiles += f'<article class="tile" data-launch-step="{i}"><div class="tile-copy"><span class="vh">Шаг {i:02d}</span><h3>{title}</h3><p>{text}</p></div><div class="shot">{shot(gallery, scene, title)}</div></article>'
    first = f'<section class="sec"><div class="wrap"><h2>Первый запуск за минуту</h2><div class="trio">{tiles}</div></div></section>'

    if stable:
        bullets = ''.join(f'<li>{escape(x)}</li>' for x in note_lines(stable['notes'], 4))
        news = f'''<section class="sec"><div class="wrap"><div class="panel inv news"><div><h2>Что нового</h2><ul lang="ru">{bullets}</ul>
<div class="actions">{link("releases/#" + stable["tag"], "Заметки к выпуску", "btn")}{link("releases/", "Все выпуски", "btn ghost")}{link("install/?channel=beta", "Бета-версия", "btn ghost") if beta else ""}</div></div>
<div><p class="big">{escape(stable["tag"])}</p><p>Вышла {human_date(stable["date"])}</p></div></div></div></section>'''
    else:
        news = f'<section class="sec"><div class="wrap"><h2>Что нового</h2><p class="sub">Стабильных выпусков пока нет.</p>{link("releases/", "Все выпуски", "btn")}</div></section>'

    cta = f'''<section class="sec"><div class="wrap"><div class="panel cta"><h2>Установите Journal</h2>
<p class="lead">Приложение неофициальное и бесплатное. Выберите свой телефон.</p>
<div class="plat"><a href="{page.url("install/?platform=ios")}"><span class="plat-ico">{shape_svg("cookie", "shape")}{icon("phone")}</span><strong>iPhone и iPad</strong><span>AltStore Classic или файл IPA</span></a>
<a href="{page.url("install/?platform=android")}"><span class="plat-ico">{shape_svg("sunny", "shape")}{icon("phone")}</span><strong>Android</strong><span>Файл APK или Obtainium</span></a></div></div></div></section>'''
    return hero(page, gallery) + day + rail + theme + first + news + cta
