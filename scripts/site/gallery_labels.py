"""Подписи к сценам автоматической съёмки Journal."""

from home import THEMES_BE, THEMES_EN

LABELS = {
    'absence-calendar': ('Календарь пропусков','Каляндар пропускаў','Absence calendar'),
    'absence-form': ('Добавление пропуска','Даданне пропуску','Add an absence'),
    'absence-journal': ('Журнал пропусков','Журнал пропускаў','Absence log'),
    'absence-quick': ('Быстрый пропуск','Хуткі запіс пропуску','Quick absence entry'),
    'absence-settings': ('Настройки пропусков','Налады пропускаў','Absence settings'),
    'absences': ('Пропуски','Пропускі','Absences'),
    'appearance': ('Оформление','Афармленне','Appearance'),
    'behavior': ('Поведение приложения','Паводзіны праграмы','App behaviour'),
    'bell-editor': ('Редактор звонков','Рэдактар званкоў','Edit bell times'),
    'bells-sat': ('Звонки в субботу','Званкі ў суботу','Saturday bells'),
    'bells-short': ('Сокращённый день','Скарочаны дзень','Shortened day'),
    'bells-week': ('Звонки в будни','Званкі ў будні','Weekday bells'),
    'data': ('Управление данными','Кіраванне данымі','Manage data'),
    'date-picker': ('Выбор даты','Выбар даты','Choose a date'),
    'grade-form': ('Добавление отметки','Даданне адзнакі','Record a grade'),
    'grade-journal': ('Журнал отметок','Журнал адзнак','Grade book'),
    'grades': ('Отметки','Адзнакі','Grades'),
    'group': ('Выбор группы','Выбар групы','Choose a group'),
    'home-compact': ('Компактная главная','Кампактны галоўны экран','Compact home'),
    'home-details': ('Подробная главная','Падрабязны галоўны экран','Detailed home'),
    'layout': ('Вид главной','Выгляд галоўнага экрана','Home layout'),
    'lesson': ('Учебная пара','Вучэбная пара','Class details'),
    'mark': ('Пометка','Нататка','Class note'),
    'schedule': ('Расписание','Расклад','Timetable'),
    'schedule-menu': ('Меню расписания','Меню раскладу','Timetable menu'),
    'schedule-settings': ('Настройки расписания','Налады раскладу','Timetable settings'),
    'settings': ('Настройки','Налады','Settings'),
    'subject': ('Предмет','Прадмет','Subject'),
    'task-form': ('Добавление задания','Даданне задання','Add an assignment'),
    'tasks': ('Задания','Заданні','Assignments'),
    'theme-picker': ('Выбор темы','Выбар тэмы','Choose a theme'),
    'whole-day': ('Весь день','Увесь дзень','The whole day'),
}


def scene_name(page, scene, palette):
    if scene in LABELS:
        return page.t(*LABELS[scene])
    if scene.startswith('welcome-'):
        return page.t('Первый запуск','Першы запуск','First launch') + ' · ' + scene.split('-')[1]
    for index, theme in enumerate(palette):
        if scene == 'home-' + theme['id']:
            return page.t('Главная','Галоўны экран','Home') + ' · ' + page.t(theme['name'], THEMES_BE[index], THEMES_EN[index])
    raise ValueError('Нужен перевод сцены ' + scene)
