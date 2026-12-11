import 'package:material_ui/material_ui.dart';

enum TourCue { none, swipeH, tap, hold, swipeL, pull }

enum TourTarget {
  dayCard('day-card', 0, 48),
  quickActions('quick-actions', 0, 20),
  dayStrip('day-strip', 1, 24),
  lessonOpen('lesson-open', 1, 28),
  lessonHold('lesson-hold', 1, 28),
  taskSwipe('task-swipe', 0, 28),
  pullRefresh('pull-refresh', 1, 16),
  tabs('tabs', 2, 24),
  settings('settings', 0, 26),
  tabsEnd('tabs-end', 2, 24);

  const TourTarget(this.id, this.tab, this.radius);
  final String id;
  final int tab;
  final double radius;
}

class TourStep {
  const TourStep(
    this.target,
    this.title,
    this.body,
    this.icon, [
    this.cue = TourCue.none,
  ]);

  final TourTarget target;
  final String title;
  final String body;
  final IconData icon;
  final TourCue cue;

  static const all = [
    TourStep(
      TourTarget.dayCard,
      'Ход дня',
      'Текущая пара, минуты до её конца и весь день по звонкам. Стрелка в углу сворачивает карточку в тонкую полоску.',
      Icons.schedule_rounded,
    ),
    TourStep(
      TourTarget.quickActions,
      'Быстрые действия',
      'Отметка, снятие пропуска и пометка — без захода в расписание.',
      Icons.bolt_outlined,
    ),
    TourStep(
      TourTarget.dayStrip,
      'Лента дней',
      'Листайте ленту или само расписание влево и вправо — откроется соседний день. Сб и Вс отмечены красным.',
      Icons.calendar_today_outlined,
      TourCue.swipeH,
    ),
    TourStep(
      TourTarget.lessonOpen,
      'Откройте пару',
      'Нажмите на пару: подробности, пропуск, отметка и пометка — в одной шторке.',
      Icons.touch_app_outlined,
      TourCue.tap,
    ),
    TourStep(
      TourTarget.lessonHold,
      'Удержите пару',
      'Короткое удержание отмечает пропуск или снимает его — без лишних шагов.',
      Icons.pan_tool_alt_outlined,
      TourCue.hold,
    ),
    TourStep(
      TourTarget.taskSwipe,
      'Смахните запись',
      'Смахните запись влево в журнале или списке заданий, чтобы удалить. Отменить можно в сообщении внизу.',
      Icons.swipe_left_outlined,
      TourCue.swipeL,
    ),
    TourStep(
      TourTarget.pullRefresh,
      'Потяните вниз',
      'Потяните список вниз — расписание обновится с сайта колледжа.',
      Icons.refresh_rounded,
      TourCue.pull,
    ),
    TourStep(
      TourTarget.tabs,
      'Отметки и пропуски',
      'Средний балл по предметам и учёт пропусков — в двух последних вкладках.',
      Icons.star_outline_rounded,
    ),
    TourStep(
      TourTarget.settings,
      'Настройки',
      'Тема, звонки, копии данных и этот тур. Пройти его снова можно в разделе «Поведение».',
      Icons.settings_outlined,
    ),
  ];
}
