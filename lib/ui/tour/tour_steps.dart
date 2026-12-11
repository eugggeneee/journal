enum TourTarget {
  dayCard('day-card', 0),
  quickActions('quick-actions', 0),
  dayStrip('day-strip', 1),
  lessonOpen('lesson-open', 1),
  lessonHold('lesson-hold', 1),
  // Старый идентификатор сохраняет преемственность сценариев галереи.
  taskOpen('task-swipe', 0),
  pullRefresh('pull-refresh', 1),
  tabs('tabs', 2),
  settings('settings', 0),
  tabsEnd('tabs-end', 2);

  const TourTarget(this.id, this.tab);
  final String id;
  final int tab;
}

class TourStep {
  const TourStep(this.target, this.title, this.body);

  final TourTarget target;
  final String title;
  final String body;

  static const all = [
    TourStep(
      TourTarget.dayCard,
      'Ход дня',
      'Нажмите стрелку, чтобы свернуть или развернуть карточку.',
    ),
    TourStep(
      TourTarget.quickActions,
      'Быстрые действия',
      'Нажмите «Отметка», чтобы открыть форму. Сохранять ничего не нужно.',
    ),
    TourStep(
      TourTarget.dayStrip,
      'Лента дней',
      'Выберите другую дату или проведите по ленте вбок.',
    ),
    TourStep(
      TourTarget.lessonOpen,
      'Подробности пары',
      'Нажмите пару, чтобы открыть подробности.',
    ),
    TourStep(
      TourTarget.lessonHold,
      'Быстрый пропуск',
      'Удержите выделенную пару, чтобы открыть выбор причины. Сохранять не нужно.',
    ),
    TourStep(
      TourTarget.taskOpen,
      'Задание',
      'Нажмите на задание, чтобы открыть его.',
    ),
    TourStep(
      TourTarget.pullRefresh,
      'Обновление',
      'Потяните список пар вниз, чтобы обновить расписание.',
    ),
    TourStep(
      TourTarget.tabs,
      'Отметки и пропуски',
      'Откройте вкладку «Пропуски» на панели навигации.',
    ),
    TourStep(
      TourTarget.settings,
      'Настройки',
      'Откройте настройки. Повторить тур можно в разделе «Поведение».',
    ),
  ];
}
