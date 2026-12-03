"""Справка для студента и восстановление маршрута при ошибке адреса."""
from layout import LANGS, NAV, Page
from material import BASE

TOPICS = {
    'start': (
        ('Первый учебный день','Першы навучальны дзень','Your first day'),
        ('Выберите группу и подтвердите звонки для будней, субботы и сокращённого дня. Проверьте первую пару на главной. В настройках можно поменять группу и каждый профиль звонков.',
         'Выберыце групу і пацвердзіце званкі для будняў, суботы і скарочанага дня. Праверце першую пару на галоўным экране. Групу і расклад званкоў можна змяніць у наладах.',
         'Choose your group and confirm the bells for weekdays, Saturdays and shortened days. Check the first class on Home. You can change your group and each bell profile in Settings.'), 'group'),
    'offline': (
        ('Расписание без сети','Расклад без інтэрнэту','Using the timetable offline'),
        ('Откройте нужный день при подключении к интернету. После загрузки его можно открыть без сети. Если время или аудитория изменились, сверьтесь с сайтом колледжа и обновите расписание.',
         'Адкрыйце патрэбны дзень з падлучэннем да інтэрнэту. Пасля загрузкі ён будзе даступны без сеткі. Калі час ці аўдыторыя змяніліся, зверцеся да сайта каледжа і абнавіце расклад.',
         'Open the day you need while online. Once downloaded, it stays available without a connection. If the time or room changes, check the college timetable and refresh the day.'), 'schedule'),
    'backup': (
        ('Резервная копия и смена канала','Рэзервовая копія і змена канала','Backups and switching channels'),
        ('Откройте настройки данных и экспортируйте копию в JSON или буфер обмена. Сохраните файл отдельно от телефона. Стабильная версия и бета используют один идентификатор Journal. Перед заменой сборки сделайте копию и проверьте номер нужного выпуска.',
         'Адкрыйце налады даных і экспартуйце копію ў JSON або буфер абмену. Захавайце файл асобна ад тэлефона. Стабільная версія і бэта маюць адзін ідэнтыфікатар Journal. Перад зменай зборкі зрабіце копію і праверце нумар выпуску.',
         'Open the data settings and export a JSON backup or copy it to the clipboard. Keep a copy off your phone. Stable and beta share the same Journal application ID. Back up and check the target release before switching builds.'), 'data'),
    'refresh': (
        ('Продление подписи на iPhone','Падаўжэнне подпісу на iPhone','Refreshing the iPhone signature'),
        ('При бесплатной учётной записи Apple подпись действует семь дней. До окончания срока откройте My Apps в AltStore Classic и нажмите Refresh. При локальном AltServer компьютер должен быть доступен телефону. В версиях Classic с Remote AltServer можно настроить удалённый сервер по инструкции AltStore.',
         'З бясплатным акаўнтам Apple подпіс дзейнічае сем дзён. Да заканчэння тэрміну адкрыйце My Apps у AltStore Classic і націсніце Refresh. Пры лакальным AltServer камп’ютар павінен быць даступны тэлефону. Калі версія Classic падтрымлівае Remote AltServer, можна наладзіць аддалены сервер.',
         'With a free Apple Account the signature lasts seven days. Before it expires, open My Apps in AltStore Classic and tap Refresh. When using local AltServer your computer must be reachable. Classic versions supporting Remote AltServer can use a configured remote server.'), None),
}


def help_topic(page, key, gallery):
    title, text, scene = TOPICS[key]
    body = f'<p>{page.t(*text)}</p>'
    if scene:
        src = gallery.screen(scene,width=360,framed=False)
        body += f'<figure class="shot"><img width="240" height="522" loading="lazy" src="{src}" alt="{page.t(*title)}"></figure>'
    else:
        body += '<p><a href="https://faq.altstore.io/altstore-classic/remote-altservers">Remote AltServer</a></p>'
    return f'<article class="article"><h1>{page.t(*title)}</h1>{body}</article>'


def not_found(assets):
    panels = ''
    for key,(lang, name) in LANGS.items():
        p = Page(key,assets)
        title = p.t('Такой пары в расписании нет','Такой пары ў раскладзе няма','An empty slot in the timetable')
        text = p.t('Страница по этому адресу не найдена.','Старонка па гэтым адрасе не знойдзена.','No page was found at this address.')
        links = p.link('',p.t('На главную','На галоўную','Home'),'button')
        links += ''.join(p.link(k,p.t(*NAV[k]),'button alt') for k in ('install/','releases/','help/'))
        panels += f'<section class="error-panel" data-locale="{key}" lang="{lang}"><h1>{title}</h1><p>{text}</p><div class="actions">{links}</div></section>'
    return f'''<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>404 · Journal</title><link rel="stylesheet" href="{assets['css']}"><header><a class="brand" href="{BASE}"><img src="{assets['logo']}" alt=""> Journal</a></header>
<main class="error-page"><div class="lost-time" aria-hidden="true">4:04</div>{panels}</main><script>
const pathLang=location.pathname.split('/')[2];let saved;try{{saved=localStorage.getItem('journal-language')}}catch{{}}
const available=['ru','bel','en'];const system=(navigator.languages||[navigator.language]).map(x=>x.split('-')[0]).map(x=>x==='be'?'bel':x).find(x=>available.includes(x));
const lang=[pathLang,saved,system,'en'].find(x=>available.includes(x));document.documentElement.lang=lang==='bel'?'be':lang;
for(const panel of document.querySelectorAll('[data-locale]'))panel.hidden=panel.dataset.locale!==lang;
</script></html>'''
