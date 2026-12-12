import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../logic/schedule/current_lesson.dart';
import 'scope.dart';

/// Snapshot captured when opening a form, never re-selected during editing.
({LessonSlot slot, DaySchedule schedule})? currentLessonForForm(
  BuildContext context,
  DateTime now,
) {
  final store = context.getInheritedWidgetOfExactType<StoreScope>()!.notifier!;
  final group = store.settings.group;
  final schedule = store.cachedSchedule(group, now);
  if (schedule == null) return null;
  final slot = currentLesson(
    now: now,
    group: group,
    schedule: schedule,
    bells: store.bellProfileFor(now),
  );
  return slot == null ? null : (slot: slot, schedule: schedule);
}
