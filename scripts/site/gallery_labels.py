"""Подписи и разделы сцен автоматической съёмки Journal."""

LABELS = {
    'absence-calendar': 'Календарь пропусков',
    'absence-form': 'Добавление пропуска',
    'absence-journal': 'Журнал пропусков',
    'absence-quick': 'Быстрый пропуск',
    'absence-settings': 'Настройки пропусков',
    'absences': 'Пропуски',
    'appearance': 'Оформление',
    'behavior': 'Поведение приложения',
    'bell-editor': 'Редактор звонков',
    'bells-sat': 'Звонки в субботу',
    'bells-short': 'Сокращённый день',
    'bells-week': 'Звонки в будни',
    'data': 'Управление данными',
    'date-picker': 'Выбор даты',
    'grade-form': 'Добавление отметки',
    'grade-journal': 'Журнал отметок',
    'grades': 'Отметки',
    'group': 'Выбор группы',
    'home-compact': 'Компактная главная',
    'home-details': 'Подробная главная',
    'layout': 'Вид главной',
    'lesson': 'Учебная пара',
    'mark': 'Пометка',
    'schedule': 'Расписание',
    'schedule-menu': 'Меню расписания',
    'schedule-settings': 'Настройки расписания',
    'settings': 'Настройки',
    'subject': 'Предмет',
    'teacher-schedule': 'Расписание преподавателя',
    'teacher-schedule-picker': 'Выбор преподавателя',
    'teacher-schedule-range': 'Период расписания преподавателя',
    'task-form': 'Добавление задания',
    'tasks': 'Задания',
    'theme-picker': 'Выбор темы',
    'whole-day': 'Весь день',
    'rest-day-mark': 'Пометка на выходной',
}

HOME_VIEWS = {'home-default', 'home-compact', 'home-details'}
CATEGORIES = ('Главная', 'Расписание', 'Отметки', 'Пропуски', 'Задания', 'Звонки', 'Темы', 'Настройки', 'Первый запуск')


def scene_name(scene, palette):
    if scene in LABELS:
        return LABELS[scene]
    if scene.startswith('welcome-'):
        return 'Первый запуск, шаг ' + scene.split('-', 1)[1]
    for theme in palette:
        if scene == 'home-' + theme['id']:
            return 'Главная, ' + theme['name'].lower()
    raise ValueError('Нужна подпись сцены ' + scene)


def category(scene, palette):
    if scene in HOME_VIEWS:
        return 'Главная'
    if scene.startswith('home-') and scene[5:] in {p['id'] for p in palette}:
        return 'Темы'
    if scene.startswith('welcome') or scene == 'group':
        return 'Первый запуск'
    if scene.startswith('bell'):
        return 'Звонки'
    if scene.startswith('grade') or scene == 'grades':
        return 'Отметки'
    if scene.startswith('absence'):
        return 'Пропуски'
    if scene.startswith('task'):
        return 'Задания'
    if scene in ('theme-picker', 'appearance'):
        return 'Темы'
    if scene in ('schedule', 'schedule-menu', 'lesson', 'whole-day', 'subject', 'date-picker', 'mark', 'schedule-settings',
                 'teacher-schedule', 'teacher-schedule-picker', 'teacher-schedule-range', 'rest-day-mark'):
        return 'Расписание'
    return 'Настройки'
