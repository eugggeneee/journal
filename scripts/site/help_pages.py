"""Справка, обращение к разработчику, приватность и страница 404."""
from html import escape

from guides import TOPICS
from layout import PAGE_ART, head, shot
from material import BASE
from shapes import shape_svg

PRIVACY = [
    ('Что хранит приложение', 'Записи и настройки Journal лежат на вашем устройстве. Расписание загружается с сайта колледжа, обновления проверяются через GitHub.'),
    ('Что хранит сайт', 'Только выбранные цвет и режим оформления, в памяти браузера. Аккаунтов и счётчиков нет.'),
    ('Что происходит с обращением', 'Браузер шифрует сообщение и контакт ключом разработчика. После подтверждения в GitHub имя вашего аккаунта и факт обращения видны публично. Расшифрованный текст остаётся в закрытом репозитории разработчика.'),
]


def feedback_form(key):
    kinds = ''.join(f'<option value="{k}">{v}</option>' for k, v in (('bug', 'Ошибка'), ('idea', 'Идея'), ('question', 'Вопрос')))
    return f'''<form data-feedback data-key="{key}" data-ready="Подтвердите создание Issue в GitHub." data-long="Скопируйте зашифрованный текст и вставьте его в Issue." data-error="Шифрование не удалось. Попробуйте ещё раз.">
<label class="field">О чём вы пишете<select name="kind">{kinds}</select></label>
<label class="field">Платформа<select name="platform"><option>iOS</option><option>Android</option><option>Web</option></select></label>
<label class="field">Версия Journal<input maxlength="48" name="version" placeholder="Например, v1.0.2"></label>
<label class="field">Сообщение<textarea name="message" required maxlength="6000" rows="6"></textarea></label>
<label class="field">Email или Telegram, если нужен личный ответ<input name="contact" maxlength="180"></label>
<label class="check"><input type="checkbox" name="publish"> Можно опубликовать суть обращения без контакта</label>
<button type="submit" disabled class="btn">Подготовить обращение</button><p role="status" class="sub" style="margin-top:1rem"></p>
<div data-next hidden><textarea data-envelope readonly aria-label="Зашифрованное обращение" class="field" style="width:100%;max-width:46rem;margin-top:12px;padding:1rem;border-radius:20px"></textarea>
<div class="actions" style="margin-top:12px"><a data-issue class="btn">Продолжить в GitHub</a></div></div></form>
<noscript><p class="hint">Для шифрования нужен JavaScript.</p></noscript>'''


def help_content(page, gallery, key, title='Помощь', lead='Ответы на частые вопросы и прямая связь с разработчиком.'):
    faq = ''
    for slug, title, text, scene in TOPICS:
        figure = f'<figure class="shot" style="width:min(220px,100%);margin-top:1rem">{shot(gallery, scene, title)}</figure>' if scene and gallery.has(f'ios/light/{scene}-framed-light.webp') else ''
        extra = '<p><a href="https://faq.altstore.io/altstore-classic/remote-altservers">Remote AltServer</a></p>' if slug == 'refresh' else ''
        faq += f'<details class="fold" id="{slug}"><summary>{title}</summary><div><p>{text}</p>{extra}{figure}</div></details>'
    aside = (f'<aside class="panel pc"><h2>Не нашли ответ?</h2><p style="margin:1rem 0 1.4rem">Напишите разработчику. Сообщение шифруется прямо в браузере.</p>'
             f'{page.link("help/#feedback", "Написать", "btn")}</aside>')
    faq = f'<div class="grid2" style="align-items:start"><div>{faq}</div>{aside}</div>'
    privacy = ''.join(f'<h3 style="margin-top:1.4rem">{t}</h3><p style="margin-top:.4rem;max-width:60ch">{p}</p>' for t, p in PRIVACY)
    tabs = ''.join(f'<button type="button" role="tab" data-tab="{k}" aria-selected="{"true" if i == 0 else "false"}">{v}</button>'
                   for i, (k, v) in enumerate((('faq', 'Вопросы'), ('feedback', 'Написать разработчику'), ('privacy', 'Приватность'))))
    return (head(title, lead, PAGE_ART['help/'])
            + f'''<div class="wrap" data-tabs data-help><div class="tabs"><div class="seg" role="tablist" aria-label="Разделы помощи">{tabs}</div></div>
<div data-pane="faq" id="faq">{faq}</div>
<div data-pane="feedback" id="feedback"><p class="sub" style="margin-bottom:1.4rem">Форма шифрует текст и контакт. Для отправки войдите в GitHub: имя аккаунта и факт обращения будут видны в публичном Issue.</p>{feedback_form(page.assets["key"])}</div>
<div data-pane="privacy" id="privacy">{privacy}</div></div>''')


def help_page(page, gallery, key):
    return help_content(page, gallery, key)


def not_found(page):
    body = f'''<div class="lost">{shape_svg('cookie', 'shape lost-shape', 'cookie,sunny,clover,flower')}<div><p class="time" aria-hidden="true">4:04</p>
<h1>Такой пары в расписании нет</h1><p class="lead" style="margin-inline:auto">Страницы по этому адресу не нашлось. Ошибка в адресе или страницу переместили.</p>
<div class="actions">{page.link("", "На главную", "btn")}{page.link("install/", "Установка", "btn alt")}{page.link("releases/", "Выпуски", "btn alt")}{page.link("help/", "Помощь", "btn alt")}</div></div></div>'''
    html = page.html('404', 'Страница не найдена', body, 'Страница не найдена')
    return html.replace('<main id="main">', '<main id="main">', 1)
