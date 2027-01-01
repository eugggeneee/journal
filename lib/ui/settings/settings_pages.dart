import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/file_io.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/limits.dart';
import '../app/scope.dart';
import '../app/notification_sync.dart';
import '../app/lesson_tracking_bridge.dart';
import '../app/lesson_tracking.dart';
import '../../logic/reminders.dart';
import '../../logic/schedule/check_coordinator.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/feedback.dart';
import '../kit/components/expressive.dart';
import '../kit/components/widgets.dart';
import '../kit/components/record_list.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/selectors.dart';
import '../kit/inputs/settings_tiles.dart';
import '../kit/sheets/sheet.dart';
import 'bells_page.dart';
import 'group_picker.dart';
import 'settings_group.dart';

import 'settings_loading.dart';

part 'schedule_settings.dart';
part 'absence_settings.dart';
part 'behavior_settings.dart';
part 'alert_settings.dart';
part 'data_settings.dart';

/// Каркас вложенной страницы настроек: крупный заголовок и содержимое.
class SettingsScaffold extends StatelessWidget {
  const SettingsScaffold({
    super.key,
    required this.title,
    required this.children,
  });
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.cs.surface,
    body: SubPageScroll(
      title: title,
      slivers: [
        Inset(top: JournalLayout.space2, children: children),
        SliverToBoxAdapter(
          child: SizedBox(
            height: JournalLayout.space3 + MediaQuery.paddingOf(context).bottom,
          ),
        ),
      ],
    ),
  );
}

Future<bool> _confirmSettingsAction(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  return confirmDialog(
    context,
    icon: icon,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
  );
}
