import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../../core/haptics.dart';
import '../animation/motion.dart';
import '../animation/physical_motion.dart';
import '../animation/reveal.dart';
import '../foundation/journal_theme.dart';

// Only screens with bottom-aligned controls subscribe. Measure the actual
// content because the action moves onto a second line at large text sizes.
class _FeedbackHeight extends ValueNotifier<double> {
  _FeedbackHeight() : super(0);
  int generation = 0;
}

final _heights = Expando<_FeedbackHeight>();

ValueListenable<double> feedbackHeight(BuildContext context) =>
    _heights[ScaffoldMessenger.of(context)] ??= _FeedbackHeight();

enum FeedbackTone { info, success, problem }

AnimationStyle _feedbackTiming(BuildContext context) => context.reduceMotion
    ? AnimationStyle.noAnimation
    : AnimationStyle(duration: Motion.short, reverseDuration: Motion.press);

/// A floating bar must fit above the bottom navigation, FAB and keyboard.
bool _feedbackIsDocked(MediaQueryData? media) {
  if (media == null) return false;
  final available =
      media.size.height - media.viewInsets.bottom - media.padding.vertical;
  final textScale = media.textScaler.scale(16) / 16;
  return available < 256 + textScale * 76;
}

typedef _NoticeColors = ({Color surface, Color ink, IconData icon});

_NoticeColors _feedbackColors(ColorScheme cs, FeedbackTone tone) =>
    switch (tone) {
      FeedbackTone.info => (
        surface: cs.inverseSurface,
        ink: cs.onInverseSurface,
        icon: Icons.info_outline_rounded,
      ),
      FeedbackTone.success => (
        surface: cs.secondaryContainer,
        ink: cs.onSecondaryContainer,
        icon: Icons.check_rounded,
      ),
      FeedbackTone.problem => (
        surface: cs.errorContainer,
        ink: cs.onErrorContainer,
        icon: Icons.error_outline_rounded,
      ),
    };

void _showFeedback(
  ScaffoldMessengerState messenger,
  Widget message, {
  required FeedbackTone tone,
  required Duration duration,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final context = messenger.context;
  final media = MediaQuery.maybeOf(context);
  final docked = _feedbackIsDocked(media);
  final wide = !docked && (media?.size.width ?? 0) >= 600;
  final colors = _feedbackColors(context.cs, tone);
  final readableDuration =
      onAction != null &&
          media?.accessibleNavigation == true &&
          duration < const Duration(seconds: 12)
      ? const Duration(seconds: 12)
      : duration;

  messenger.clearSnackBars();
  final height = _heights[messenger];
  final generation = height == null ? null : ++height.generation;
  final controller = messenger.showSnackBar(
    SnackBar(
      behavior: docked ? SnackBarBehavior.fixed : SnackBarBehavior.floating,
      width: wide ? 560 : null,
      margin: docked || wide
          ? null
          : const JournalInsets.fromLTRB(12, 0, 12, 10),
      backgroundColor: colors.surface,
      elevation: docked ? 0 : 4,
      shape: RoundedRectangleBorder(
        borderRadius: docked
            ? const BorderRadius.vertical(
                top: Radius.circular(JournalLayout.shapeL),
              )
            : BorderRadius.circular(JournalLayout.shapeL),
      ),
      padding: const JournalInsets.symmetric(horizontal: 14, vertical: 8),
      content: LayoutBuilder(
        builder: (context, box) {
          if (height != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (height.generation != generation || !context.mounted) return;
              final measured = context.size?.height;
              if (measured != null) height.value = measured + (wide ? 48 : 30);
            });
          }
          final effectiveWidth =
              box.maxWidth * 14 / MediaQuery.textScalerOf(context).scale(14);
          final content = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (effectiveWidth >= 148) ...[
                ExcludeSemantics(
                  child: MotionValue(
                    target: 1.0,
                    initialValue: .82,
                    speed: MotionSpeed.fast,
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: colors.ink.withValues(alpha: .10),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(colors.icon, color: colors.ink, size: 18),
                    ),
                    builder: (context, amount, child) => Transform.scale(
                      scale: amount.clamp(.82, 1.035).toDouble(),
                      transformHitTests: false,
                      child: child,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: DefaultTextStyle.merge(
                  style: (context.tt.bodyMedium ?? const TextStyle()).copyWith(
                    color: colors.ink,
                    fontWeight: FontWeight.w500,
                  ),
                  child: message,
                ),
              ),
            ],
          );
          if (actionLabel == null || onAction == null) return content;
          final button = PressScale(
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: colors.ink,
                backgroundColor: colors.ink.withValues(alpha: .12),
                padding: const JournalInsets.symmetric(horizontal: 12),
                minimumSize: const Size(48, 40),
                shape: const StadiumBorder(),
              ),
              onPressed: () {
                messenger.hideCurrentSnackBar(
                  reason: SnackBarClosedReason.action,
                );
                onAction();
              },
              child: Text(actionLabel, textAlign: TextAlign.center),
            ),
          );
          if (effectiveWidth < 310) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                content,
                const SizedBox(height: 4),
                Align(alignment: AlignmentDirectional.centerEnd, child: button),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: content),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .42),
                child: button,
              ),
            ],
          );
        },
      ),
      persist: false,
      showCloseIcon: false,
      duration: readableDuration,
    ),
    snackBarAnimationStyle: _feedbackTiming(context),
  );
  if (height != null) {
    controller.closed.then((_) {
      if (height.generation == generation) height.value = 0;
    });
  }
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

void showFeedbackAction(
  ScaffoldMessengerState m,
  Widget message, {
  required String label,
  required VoidCallback action,
  Duration duration = const Duration(seconds: 4),
  FeedbackTone tone = FeedbackTone.info,
}) => _showFeedback(
  m,
  message,
  tone: tone,
  duration: duration,
  actionLabel: label,
  onAction: action,
);

void showNote(
  ScaffoldMessengerState m,
  String message, {
  FeedbackTone tone = FeedbackTone.info,
}) => _showFeedback(m, Text(message), tone: tone, duration: Motion.note);

void showSuccess(ScaffoldMessengerState m, String message) =>
    showNote(m, message, tone: FeedbackTone.success);

void showProblem(ScaffoldMessengerState m, String message) =>
    showNote(m, message, tone: FeedbackTone.problem);
