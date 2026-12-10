import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/file_io.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../logic/limits.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/feedback.dart';
import '../kit/components/expressive.dart';
import '../kit/components/gesture_guide.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/selectors.dart';
import '../kit/inputs/settings_tiles.dart';
import '../kit/sheets/sheet.dart';
import 'bells_page.dart';
import 'group_picker.dart';

part 'schedule_settings.dart';
part 'absence_settings.dart';
part 'behavior_settings.dart';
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
    body: ContentFrame(
      child: CustomScrollView(
        slivers: [
          SubHeader(title),
          Inset(children: children),
          SliverToBoxAdapter(
            child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom),
          ),
        ],
      ),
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
  final answer = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: SettingsBadge(
        icon: icon,
        tone: Tone(ctx.cs.primaryContainer, ctx.cs.onPrimaryContainer),
      ),
      title: Text(title, textAlign: TextAlign.center),
      content: Text(message, textAlign: TextAlign.center),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return answer ?? false;
}
