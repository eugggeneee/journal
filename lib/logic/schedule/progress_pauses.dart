import '../../data/models.dart';

/// Canonical Home/widget pause labels. A gap in the *numbering* is not
/// sufficient: a missing configured bell has to intersect the interval.
enum ProgressPause {
  window,
  lunch,
  pause;

  String get label => switch (this) {
    window => 'Окно',
    lunch => 'Обед',
    pause => 'Перерыв',
  };
  String get wire => this == pause ? 'break' : name;
}

ProgressPause? progressGap(
  BellProfile profile,
  BellSlot previous,
  int? previousNumber,
  BellSlot next,
) {
  if (previous.end >= next.start) return null;
  if (profile.slots.values.any(
    (b) => b.start < next.start && b.end > previous.end,
  ))
    return ProgressPause.window;
  return previousNumber != null && profile.isLunchAfter(previousNumber)
      ? ProgressPause.lunch
      : ProgressPause.pause;
}

bool visibleInnerPause(
  int number,
  BellSlot bell,
  Iterable<(int, BellSlot)> timed,
) {
  final start = bell.breakStart, end = bell.breakEnd;
  return start != null &&
      end != null &&
      !timed.any((v) => v.$1 != number && v.$2.start < end && v.$2.end > start);
}
