import 'package:material_ui/material_ui.dart';

import '../../../core/haptics.dart';
import '../animation/motion.dart';
import '../foundation/journal_theme.dart';

AnimationStyle _feedbackTiming(BuildContext context) => context.reduceMotion
    ? AnimationStyle.noAnimation
    : AnimationStyle(duration: Motion.short, reverseDuration: Motion.press);

/// Для короткой области над клавиатурой плавающая плашка может уйти за край
/// (особенно вместе с нижней навигацией, FAB и крупным доступным шрифтом).
SnackBarBehavior? _feedbackBehavior(BuildContext context) {
  final media = MediaQuery.maybeOf(context);
  if (media == null) return null;
  final available =
      media.size.height - media.viewInsets.bottom - media.padding.vertical;
  final textScale = media.textScaler.scale(16) / 16;
  return available < 256 + textScale * 76 ? SnackBarBehavior.fixed : null;
}

/// Сообщение с кнопкой «Отменить». Возвращает управление, пока действие обратимо.
void showUndo(ScaffoldMessengerState m, String message, VoidCallback onUndo) =>
    showFeedbackAction(
      m,
      Text(message),
      label: 'Отменить',
      action: () {
        Haptics.selection();
        onUndo();
      },
      duration: Motion.undo,
    );

/// На узких экранах с крупным шрифтом действие занимает отдельную строку.
void showFeedbackAction(
  ScaffoldMessengerState m,
  Widget message, {
  required String label,
  required VoidCallback action,
  Duration duration = const Duration(seconds: 4),
}) {
  final accent = m.context.cs.inversePrimary;
  m.clearSnackBars();
  m.showSnackBar(
    SnackBar(
      behavior: _feedbackBehavior(m.context),
      padding: const JournalInsets.symmetric(horizontal: 16, vertical: 4),
      content: LayoutBuilder(
        builder: (context, box) {
          final button = TextButton(
            style: TextButton.styleFrom(
              foregroundColor: accent,
              padding: const JournalInsets.symmetric(horizontal: 8),
            ),
            onPressed: () {
              m.hideCurrentSnackBar(reason: SnackBarClosedReason.action);
              action();
            },
            child: Text(label, textAlign: TextAlign.center),
          );
          final effectiveWidth =
              box.maxWidth * 14 / MediaQuery.textScalerOf(context).scale(14);
          if (effectiveWidth < 300) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const JournalInsets.only(top: 8),
                  child: message,
                ),
                Align(alignment: AlignmentDirectional.centerEnd, child: button),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: message),
              const SizedBox(width: 8),
              Flexible(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  widthFactor: 1,
                  child: button,
                ),
              ),
            ],
          );
        },
      ),
      persist: false,
      showCloseIcon: false,
      duration: duration,
    ),
    snackBarAnimationStyle: _feedbackTiming(m.context),
  );
}

void showNote(ScaffoldMessengerState m, String message) {
  m.clearSnackBars();
  m.showSnackBar(
    SnackBar(
      behavior: _feedbackBehavior(m.context),
      content: Text(message),
      persist: false,
      duration: Motion.note,
    ),
    snackBarAnimationStyle: _feedbackTiming(m.context),
  );
}
