/// Работа с датами и русскими названиями (без intl — меньше точек отказа).
library;

const _weekdays = [
  'Понедельник',
  'Вторник',
  'Среда',
  'Четверг',
  'Пятница',
  'Суббота',
  'Воскресенье',
];
const _weekdaysShort = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
const _monthsGen = [
  'января',
  'февраля',
  'марта',
  'апреля',
  'мая',
  'июня',
  'июля',
  'августа',
  'сентября',
  'октября',
  'ноября',
  'декабря',
];
const _monthsNom = [
  'Январь',
  'Февраль',
  'Март',
  'Апрель',
  'Май',
  'Июнь',
  'Июль',
  'Август',
  'Сентябрь',
  'Октябрь',
  'Ноябрь',
  'Декабрь',
];

String two(int n) => n.toString().padLeft(2, '0');

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
const _galleryClock = String.fromEnvironment('JOURNAL_CLOCK');
DateTime journalNow() =>
    _galleryClock.isEmpty ? DateTime.now() : DateTime.parse(_galleryClock);
DateTime today() => dateOnly(journalNow());

/// Sample the device wall clock at the upcoming minute boundary (including
/// its sub-second remainder), not a timer interval based on app launch.
/// A short ceiling also detects a manual system-clock adjustment while the
/// app is visible. The actual displayed frame is subject to OS scheduling.
Duration nextDeviceMinuteTick(
  DateTime instant, {
  Duration ceiling = const Duration(seconds: 5),
}) {
  final remainder =
      instant.microsecondsSinceEpoch % Duration.microsecondsPerMinute;
  final boundary = Duration(
    microseconds: Duration.microsecondsPerMinute - remainder,
  );
  return boundary < ceiling ? boundary : ceiling;
}

bool sameInstantMinute(DateTime a, DateTime b) =>
    a.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute ==
    b.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute;

/// Календарная дата расписания. Личные сроки продолжают использовать today().
DateTime studyDay([DateTime? instant]) =>
    dateOnly(minskClock(instant ?? journalNow()));
Duration untilStudyMidnight(DateTime instant) =>
    minskInstant(studyDay(instant), 1440).difference(instant);

/// Безопасное прибавление дней (без ошибок на переходе летнего/зимнего времени).
DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// Разница в целых днях между календарными датами.
int dayDiff(DateTime a, DateTime b) {
  final ua = DateTime.utc(a.year, a.month, a.day);
  final ub = DateTime.utc(b.year, b.month, b.day);
  return ua.difference(ub).inDays;
}

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';

/// Civil dates accepted by .journal and exposed by the schedule's day/week views.
const _firstJournalYear = 1;
const _lastJournalYear = 9999;
final firstJournalDay = DateTime(_firstJournalYear);
final lastJournalDay = DateTime(_lastJournalYear, 12, 31);

DateTime? parseYmd(String s) {
  final p = s.split('-');
  if (p.length != 3) return null;
  final y = int.tryParse(p[0]);
  final m = int.tryParse(p[1]);
  final d = int.tryParse(p[2]);
  if (y == null ||
      m == null ||
      d == null ||
      y < _firstJournalYear ||
      y > _lastJournalYear ||
      m < 1 ||
      m > 12 ||
      d < 1 ||
      d > 31) {
    return null;
  }
  // DateTime нормализует 29 февраля невисокосного года и 31 апреля.
  // В записи или резервной копии это ошибки, а не перенос на соседний день.
  final parsed = DateTime(y, m, d);
  return parsed.year == y && parsed.month == m && parsed.day == d
      ? parsed
      : null;
}

String weekdayName(DateTime d) => _weekdays[d.weekday - 1];
String weekdayShort(DateTime d) => _weekdaysShort[d.weekday - 1];

/// Суббота и воскресенье.
bool isWeekend(DateTime d) => d.weekday >= DateTime.saturday;

String longDate(DateTime d) =>
    '${_weekdays[d.weekday - 1]}, ${d.day} ${_monthsGen[d.month - 1]}';
String shortDate(DateTime d) => '${d.day} ${_monthsGen[d.month - 1]}';
String fullDate(DateTime d) => '${d.day} ${_monthsGen[d.month - 1]} ${d.year}';
String monthYear(DateTime d) => '${_monthsNom[d.month - 1]} ${d.year}';

String hhmm(DateTime d) => '${two(d.hour)}:${two(d.minute)}';

/// Минуты от полуночи → «08:30».
String fmtMin(int m) => '${two(m ~/ 60)}:${two(m % 60)}';

/// «10 мин».
String minText(int m) => '$m мин';

/// Промежуток времени: «45 мин», «2 ч», «1 ч 40 мин».
String spanText(int m) {
  if (m < 60) return '$m мин';
  final h = m ~/ 60;
  final r = m % 60;
  return r == 0 ? '$h ч' : '$h ч $r мин';
}

/// Ключ месяца: «2026-11».
String monthKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${two(d.month)}';

/// Последний день месяца.
DateTime monthEnd(DateTime d) => DateTime(d.year, d.month + 1, 0);

/// Склонение: plural(2, 'час', 'часа', 'часов') → 'часа'.
String plural(num n, String one, String few, String many) {
  if (!n.isFinite)
    throw ArgumentError.value(n, 'n', 'Число должно быть конечным');
  // A true fraction takes the genitive singular: 0,5 пары, 2,1 часа.
  // Never apply last-digit rules to the visible fractional digits.
  if (n is double && n != n.truncateToDouble()) return few;
  final a = n < 0 ? (100 - n % 100) % 100 : n % 100;
  final b = a % 10;
  if (a > 10 && a < 20) return many;
  if (b > 1 && b < 5) return few;
  if (b == 1) return one;
  return many;
}

String hoursText(int h) => '$h ${plural(h, 'час', 'часа', 'часов')}';
String pairsText(num n) {
  final form = plural(n, 'пара', 'пары', 'пар');
  final number = n is double && n == n.truncateToDouble()
      ? n.toInt().toString()
      : n.toString().replaceAll('.', ',');
  return '$number $form';
}

/// Prefixed/qualifying verbs agree with a single hour (including 21, 31…).
String hoursRemaining(int n) =>
    '${plural(n, 'остался', 'осталось', 'осталось')} ${hoursText(n)}';
String hoursMissed(int n) =>
    '${hoursText(n)} ${plural(n, 'пропущен', 'пропущено', 'пропущено')}';

/// 8.5 → «8,50»
String fmtApproxAvg(double v) => '≈ ${fmtAvg(v)}';

String fmtAvg(double v) => v.toStringAsFixed(2).replaceAll('.', ',');

String gradesText(int n) => '$n ${plural(n, 'отметка', 'отметки', 'отметок')}';
String tasksText(int n) => '$n ${plural(n, 'задание', 'задания', 'заданий')}';
String subjectsText(int n) =>
    '$n ${plural(n, 'предмет', 'предмета', 'предметов')}';
String daysText(int n) => '$n ${plural(n, 'день', 'дня', 'дней')}';
String absencesText(int n) =>
    '$n ${plural(n, 'пропуск', 'пропуска', 'пропусков')}';

/// «Сегодня» / «Завтра» / «Вчера» / день недели.
String relativeDay(DateTime d, {DateTime? relativeTo}) {
  final diff = dayDiff(d, relativeTo ?? today());
  if (diff == 0) return 'Сегодня';
  if (diff == 1) return 'Завтра';
  if (diff == -1) return 'Вчера';
  return weekdayName(d);
}

// Минск с 2011 года круглый год живёт по UTC+3. Календарные поля
// расписания не сдвигаются вместе с часовым поясом телефона.
DateTime minskClock(DateTime instant) =>
    instant.toUtc().add(const Duration(hours: 3));

DateTime minskInstant(DateTime day, int minute) =>
    DateTime.utc(day.year, day.month, day.day, 0, minute - 180).toLocal();
