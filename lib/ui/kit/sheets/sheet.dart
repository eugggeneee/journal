import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/dates.dart';
import '../animation/motion.dart';
import '../foundation/journal_theme.dart';
import '../components/widgets.dart';
import '../inputs/calendar_picker.dart';

const double _wideBreakpoint = 700;

/// На телефоне — модальная шторка снизу, на планшете и ПК — диалог по центру.
Future<T?> showAdaptiveSheet<T>(BuildContext context, WidgetBuilder builder) {
  final size = MediaQuery.sizeOf(context);
  final timing = context.reduceMotion
      ? AnimationStyle.noAnimation
      : AnimationStyle(
          duration: Motion.page,
          reverseDuration: Motion.medium,
          curve: Motion.decelerate,
          reverseCurve: Motion.standard,
        );
  if (size.width >= _wideBreakpoint) {
    return showDialog<T>(
      animationStyle: timing,
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: ctx.cs.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        insetPadding: const JournalInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: size.height * 0.9,
          ),
          child: builder(ctx),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 640),
    // Шторка выезжает быстро и мягко останавливается, а уходит плавным разгоном.
    sheetAnimationStyle: timing,
    builder: builder,
  );
}

/// Каркас шторки: заголовок, прокручиваемое содержимое и закреплённая нижняя панель.
class SheetScaffold extends StatelessWidget {
  const SheetScaffold({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.trailing,
    this.leading,
    this.footer,
    this.pinned,
    this.fill = false,
    this.adaptiveChrome = false,
  });
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? leading;
  final List<Widget> children;
  final Widget? footer;

  /// Закреплённый блок под заголовком (например, строка поиска) — не прокручивается вместе с содержимым.
  final Widget? pinned;

  /// Занять всю доступную высоту (список меняется при поиске, а шторка не должна «прыгать»).
  final bool fill;

  /// Для поиска на маленьком экране отдаёт место полю и нижнему действию,
  /// уменьшая необязательную шапку, а не прокручивая весь лист.
  final bool adaptiveChrome;

  @override
  Widget build(BuildContext context) {
    final wide = context.screen.width >= _wideBreakpoint;
    final keyboard = wide ? 0.0 : MediaQuery.viewInsetsOf(context).bottom;
    final safe = wide ? 0.0 : MediaQuery.paddingOf(context).bottom;
    // Клавиатура сдвигает всю шторку. Нижняя безопасная зона (жест «домой») остаётся внутри
    // прокручиваемой области: список доходит до самого края экрана и проезжает под индикатором,
    // а последний пункт останавливается над ним.
    final tail = keyboard > 0 ? 0.0 : safe;
    final hasFooter = footer != null;
    return Padding(
      padding: JournalInsets.only(bottom: keyboard),
      child: LayoutBuilder(
        builder: (context, limits) {
          final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
          final compact = adaptiveChrome && limits.maxHeight < 210 + 54 * scale;
          final hideHeading = compact && limits.maxHeight < 122 + 40 * scale;
          return Column(
            mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
            children: [
              if (hideHeading)
                const SizedBox.shrink()
              else
                Padding(
                  padding: compact
                      ? const JournalInsets.fromLTRB(16, 4, 12, 6)
                      : JournalInsets.fromLTRB(24, wide ? 20 : 4, 12, 12),
                  child: Row(
                    children: [
                      if (leading != null && !compact) ...[
                        leading!,
                        const SizedBox(width: 14),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                title,
                                style: compact
                                    ? context.tt.titleMedium
                                    : context.tt.headlineMedium,
                              ),
                            ),
                            if (subtitle != null && !compact)
                              Padding(
                                padding: const JournalInsets.only(top: 4),
                                child: Text(
                                  subtitle!,
                                  style: context.tt.bodyMedium?.copyWith(
                                    color: context.cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      ?trailing,
                    ],
                  ),
                ),
              if (pinned != null)
                Padding(
                  padding: compact
                      ? const JournalInsets.fromLTRB(16, 4, 16, 4)
                      : const JournalInsets.fromLTRB(24, 4, 24, 8),
                  child: pinned,
                ),
              Flexible(
                fit: fill ? FlexFit.tight : FlexFit.loose,
                child: EdgeFade(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: JournalInsets.fromLTRB(
                      24,
                      12,
                      24,
                      hasFooter ? 16 : 16 + tail,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: children,
                    ),
                  ),
                ),
              ),
              if (hasFooter)
                Container(
                  width: double.infinity,
                  padding: compact
                      ? JournalInsets.fromLTRB(16, 6, 16, 8 + tail)
                      : JournalInsets.fromLTRB(24, 12, 24, 16 + tail),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: context.cs.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                  child: footer,
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Мягкое затухание краёв прокручиваемого списка: содержимое не «обрезается» резко
/// под строкой поиска и у нижнего края шторки, а уходит плавно.
class EdgeFade extends StatelessWidget {
  const EdgeFade({super.key, required this.child, this.extent = 12});
  final Widget child;
  final double extent;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (rect) {
      final f = rect.height <= 0
          ? 0.0
          : (extent / rect.height).clamp(0.0, 0.5).toDouble();
      return LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [
          const Color(0x00000000),
          const Color(0xFF000000),
          const Color(0xFF000000),
          const Color(0x00000000),
        ],
        stops: [0, f, 1 - f, 1],
      ).createShader(rect);
    },
    child: child,
  );
}

/// Задаёт шторке со списком и поиском постоянную высоту: список меняется при вводе,
/// а сама шторка не должна «прыгать». Учитывает клавиатуру.
class SheetHeight extends StatelessWidget {
  const SheetHeight({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= _wideBreakpoint;
    final keyboard = wide ? 0.0 : MediaQuery.viewInsetsOf(context).bottom;
    final base = (size.height * 0.74).clamp(380.0, 680.0).toDouble();
    return SizedBox(
      height: math.min(base + keyboard, size.height - 80),
      child: child,
    );
  }
}

/// Подпись над блоком формы.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key, this.trailing, this.top = 20});
  final String text;
  final String? trailing;
  final double top;

  @override
  Widget build(BuildContext context) =>
      SectionHeader(text, trailing: trailing, top: top);
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = 'ОК',
  bool destructive = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(64, 48),
            backgroundColor: destructive ? ctx.cs.error : null,
            foregroundColor: destructive ? ctx.cs.onError : null,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return r ?? false;
}

Future<void> infoDialog(BuildContext context, String title, String message) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Понятно'),
          ),
        ],
      ),
    );

/// Выбор одной даты в шторке Journal (календарь Material 3 Expressive).
Future<DateTime?> pickDay(BuildContext context, DateTime initial) =>
    showDayPicker(context, initial);

Future<String?> promptText(
  BuildContext context, {
  required String title,
  String hint = '',
}) => showDialog<String>(
  context: context,
  builder: (ctx) => _PromptDialog(title: title, hint: hint),
);

class _PromptDialog extends StatefulWidget {
  const _PromptDialog({required this.title, required this.hint});
  final String title;
  final String hint;
  @override
  State<_PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<_PromptDialog> {
  final TextEditingController _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _c.text.trim();
    if (v.isEmpty) return;
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _c,
      autofocus: true,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(hintText: widget.hint),
      textInputAction: TextInputAction.done,
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Отмена'),
      ),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
        onPressed: _c.text.trim().isEmpty ? null : _submit,
        child: const Text('Добавить'),
      ),
    ],
  );
}

/// Подпись выбранной даты: «Сегодня, 31 октября» / «Среда, 28 октября».
String dayCaption(DateTime d) {
  final r = relativeDay(d);
  return '$r, ${shortDate(d)}';
}
