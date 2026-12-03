"""Обложка и развороты одного учебного дня."""
from html import escape

from material import BASE

THEMES_BE = 'Стандартная|Чорна-белая|Чырвоная|Ружовая|Пурпурная|Фіялетавая|Індыга|Сіняя|Блакітная|Бірузовая|Ізумрудная|Зялёная|Салатавая|Лаймавая|Жоўтая|Бурштынавая|Аранжавая|Каралавая|Карычневая|Шэра-сіняя'.split('|')
THEMES_EN = 'Standard|Monochrome|Red|Pink|Purple|Violet|Indigo|Blue|Light blue|Cyan|Teal|Green|Light green|Lime|Yellow|Amber|Orange|Coral|Brown|Blue grey'.split('|')


def home(page, gallery, palette, stable, beta):
    t, link = page.t, page.link
    ios = link('ios/', t('Установить на iPhone','Усталяваць на iPhone','Install on iPhone'), 'button')
    android = link('android/', t('Установить на Android','Усталяваць на Android','Install on Android'), 'button alt')
    hero = gallery.screen('home-default', width=480)
    title = t('До обеда','Да абеду','Until lunch')
    hero_html = f'''<section class="cover"><div class="cover-copy">
<div class="clockline"><time>11:10</time><span></span><time>11:50</time></div>
<h1>{title}<br><span class="time">40</span> {t('минут','хвілін','minutes')}</h1>
<p>{t('Дневник студента МГТЭК. Сейчас вторая пара. Кабинет и задания на сегодня — в Journal.',
'Дзённік навучэнца МГТЭК. Цяпер другая пара. Аўдыторыя і заданні на сёння — у Journal.',
'A student journal for MGTK. Second class is underway. Find your room and today’s assignments in Journal.')}</p>
<div class="actions">{ios}{android}</div></div><figure class="stage">
<img fetchpriority="high" width="480" height="990" sizes="(max-width:700px) 310px, 252px" srcset="{gallery.screen('home-default',width=320)} 320w, {hero} 480w" src="{hero}" alt="{t('Главная Journal в 11:10','Галоўны экран Journal а 11:10','Journal home at 11:10')}"><figcaption class="capture-label">iPhone 17 · Journal {gallery.tag}</figcaption></figure></section>'''
    moments = [
        ('schedule', t('Найти кабинет','Знайсці аўдыторыю','Find your classroom'),
         t('Откройте пару в расписании. Здесь предмет, преподаватель, кабинет и задания. Загруженные дни доступны офлайн.',
           'Адкрыйце пару ў раскладзе. Тут прадмет, выкладчык, аўдыторыя і заданні. Загружаныя дні даступныя без інтэрнэту.',
           'Open a class to see the subject, teacher, room and assignments. Downloaded days stay available offline.')),
        ('grades', t('Записать отметку','Запісаць адзнаку','Record a grade'),
         t('Добавьте отметку к предмету и проверьте, как изменился средний балл. Пропуск можно отметить прямо у пары.',
           'Дадайце адзнаку да прадмета і паглядзіце, як змяніўся сярэдні бал. Пропуск можна адзначыць каля пары.',
           'Record a grade against its subject and check your new average. Mark an absence on the class itself.')),
        ('tasks',t('Вернуться к заданию','Вярнуцца да задання','Check your assignments'),
         t('Срок и пометка остаются рядом с парой. Закончили задание — отметьте его выполненным.',
           'Тэрмін і нататка застаюцца побач з парай. Скончыўшы заданне, адзначце яго выкананым.',
           'The due date and note stay with the class. Mark the assignment complete when you finish.'))]
    stories = ''
    for index, (scene, label, copy) in enumerate(moments):
        stories += f'<details class="episode" name="episode" {"open" if index == 0 else ""}><summary>{label}</summary><p>{copy}</p><a data-zoom href="{gallery.screen(scene,width=0,framed=False)}"><img loading="lazy" width="240" height="522" src="{gallery.screen(scene,width=360,framed=False)}" alt="{label}"></a></details>'
    story = f'<section class="section"><h2>{t("Один учебный день","Адзін навучальны дзень","A day at college")}</h2><div class="episodes">{stories}</div></section>'
    lesson = gallery.screen('lesson',width=360,framed=False)
    detail = t('Пара крупным планом','Пара буйным планам','Inside a class')
    story += f'<section class="section split lesson"><div><h2>{detail}</h2><p>{moments[0][2]}</p>{link("help/offline/",t("Расписание без сети","Расклад без інтэрнэту","Using the timetable offline"))}</div><figure class="shot"><a data-zoom href="{gallery.screen("lesson",width=0,framed=False)}"><img src="{lesson}" alt="{detail}" width="240" height="522" loading="lazy"></a></figure></section>'
    buttons = ''
    for index, item in enumerate(palette):
        label = t(item['name'], THEMES_BE[index], THEMES_EN[index])
        attr = ' '.join(f'data-{mode}="{gallery.screen("home-"+item["id"],mode,320)}"' for mode in ('light','dark'))
        buttons += f'<button type="button" data-palette {attr} data-icon="{BASE}icons/{item["id"]}.png" style="--seed:#{item["seed"]}" aria-label="{label}" title="{label}" aria-pressed="{str(index==0).lower()}"></button>'
    themes = f'''<section class="section split" data-themes><div><h2>{t('Цвет вашего дня','Колер вашага дня','Your day in colour')}</h2>
<p>{t('Выберите цвет главного экрана и колокольчика Journal.','Выберыце колер галоўнага экрана і званочка Journal.','Choose a colour for the home screen and Journal bell.')}</p>
<div class="choices">{buttons}</div><div><img data-icon-preview src="{BASE}icons/default.png" width="40" height="40" alt="">
<strong aria-live="polite" data-name>{t('Стандартная','Стандартная','Standard')}</strong></div>
<label><input type="checkbox" data-demo-dark> {t('Тёмный экран','Цёмны экран','Dark screen')}</label></div>
<figure class="shot"><img data-preview loading="lazy" src="{gallery.screen('home-default',width=320)}" alt="Journal" width="320" height="680"></figure></section>'''
    themes += '<noscript>'+link('gallery/',t('Все темы в галерее','Усе тэмы ў галерэі','View all themes in the gallery'))+'</noscript>'
    if stable:
        notes = next((line.lstrip('-* ') for line in stable['notes'].splitlines() if line.strip()), '')
        news = f'''<section class="section"><div class="news"><h2>{t('Что нового','Што новага','What’s new')}</h2>
    <p>{stable['tag']} · <time>{stable['date']}</time></p><details open><summary>{t('Из заметок автора','З GitHub · на мове аўтара','From GitHub · original language')}</summary><p lang="ru">{escape(notes)}</p></details>
    <div class="actions">{link('releases/'+stable['tag']+'/', t('О выпуске','Пра выпуск','Release notes'))}
    {link('releases/beta/', t('Бета-версия','Бэта-версія','Beta channel')) if beta else ''}
    {link('releases/',t('Все выпуски','Усе выпускі','All releases'))}</div></div></section>'''
    else:
        news = '<section class="section"><h2>'+t('Что нового','Што новага','What’s new')+'</h2><p>'+t('Стабильных выпусков пока нет.','Пакуль няма стабільных выпускаў.','No stable releases have been published.')+'</p>'+link('releases/',t('Все выпуски','Усе выпускі','All releases'))+'</section>'
    start = f'''<section class="section"><h2>{t('Начните со своей группы','Пачніце са сваёй групы','Start with your group')}</h2>
<p>{t('При первом запуске выберите группу и проверьте звонки для будней, субботы и сокращённого дня. Journal читает расписание с открытой страницы колледжа. Приложение неофициальное.',
'Пры першым запуску выберыце групу і праверце званкі для будняў, суботы і скарочанага дня. Journal чытае расклад з адкрытай старонкі каледжа. Гэта неафіцыйная праграма.',
'Choose your group, then confirm bell times for weekdays, Saturdays and shortened days. Journal is an independent app that reads the college’s public timetable.')}</p><div class="actions">{ios}{android}{link("help/",t("Помощь","Дапамога","Help"))}</div></section>'''
    return hero_html + story + themes + news + start
