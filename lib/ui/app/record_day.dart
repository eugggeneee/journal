import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';

/// Dates in .journal are civil dates. Only an explicit UTC timestamp is
/// an instant to be converted to the college's time zone.
class RecordDay {
  RecordDay(DateTime date, {Absence? absence, this.group})
    : _lesson = absence?.lesson,
      _subject = absence?.subject,
      date = date.isUtc ? studyDay(date) : dateOnly(date);

  final DateTime date;
  final String? group;
  final int? _lesson;
  final String? _subject;

  int? lessonIn(List<LessonSlot> slots) {
    final number = _lesson;
    if (number == null || number <= 0 || _subject?.trim().isNotEmpty != true)
      return null;
    final matches = slots.where((s) => s.number == number);
    if (matches.length != 1) return null;
    final entries = matches.single.entries.where(
      (entry) => entry.subject == _subject,
    );
    return entries.length == 1 ? number : null;
  }
}

typedef OpenRecordDay = void Function(RecordDay day, {VoidCallback? restore});

class RecordDayScope extends InheritedWidget {
  const RecordDayScope({super.key, required this.open, required super.child});
  final OpenRecordDay open;
  static OpenRecordDay? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RecordDayScope>()?.open;

  @override
  bool updateShouldNotify(RecordDayScope oldWidget) => oldWidget.open != open;
}
