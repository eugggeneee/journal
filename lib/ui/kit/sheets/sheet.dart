import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/dates.dart';
import '../animation/motion.dart';
import '../animation/reveal.dart';
import '../foundation/journal_theme.dart';
import '../foundation/window_layout.dart';
import '../components/widgets.dart';
import '../components/shapes.dart';
import '../inputs/calendar_picker.dart';
import 'scroll_edges.dart';
import 'sheet_detents.dart';

export 'scroll_edges.dart' show EdgeFade;

const double _wideBreakpoint = 700;

bool _usesDialog(Size size) =>
    size.width >= _wideBreakpoint || isShortLandscape(size);

/// A route retains its original presentation when rotating mid-edit; don't
/// double-inset a dialog after it becomes narrow or under-inset a sheet
/// after it becomes wide.
class _SheetPresentation extends InheritedWidget {
  const _SheetPresentation({required this.dialog, required super.child});
  final bool dialog;

  static bool dialogOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_SheetPresentation>()
          ?.dialog ??
      _usesDialog(MediaQuery.sizeOf(context));

  @override
  bool updateShouldNotify(_SheetPresentation oldWidget) =>
      oldWidget.dialog != dialog;
}

bool _quietOverlay(BuildContext context) =>
    context.reduceMotion ||
    MediaQuery.accessibleNavigationOf(context) ||
    !TickerMode.valuesOf(context).enabled;

/// Та же фаза, что у барьера и фокуса штатного DialogRoute. Содержимое
/// остаётся одним целым при открытии, возврате и прерывании.
class _DialogArrival extends StatefulWidget {
  const _DialogArrival({required this.child});
  final Widget child;

  @override
  State<_DialogArrival> createState() => _DialogArrivalState();
}

class _DialogArrivalState extends State<_DialogArrival> {
  Animation<double>? _route;
  bool _requestedCalm = false;
  bool _flightCalm = false;
  bool _quiet = false;
  bool _interrupted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context)?.animation;
    final changed = !identical(route, _route);
    if (changed) {
      _route?.removeStatusListener(_onStatus);
      _route = route;
      route?.addStatusListener(_onStatus);
    }
    _requestedCalm = MotionPolicy.levelOf(context) == 1;
    _quiet = _quietOverlay(context);
    if (changed || !(route?.isAnimating ?? false)) {
      _flightCalm = _requestedCalm;
      _interrupted = false;
    }
    if (_quiet && (route?.isAnimating ?? false)) _interrupted = true;
  }

  // Форма на одном пути остаётся непрерывной, в том числе при развороте.
  // Новое движение может начаться только после достижения границы маршрута.
  void _onStatus(AnimationStatus status) {
    if (status.isAnimating) {
      // Закрытие могло начаться, пока Reduced Motion уже включён.
      if (_quiet) _interrupted = true;
      return;
    }
    if (_interrupted || _flightCalm != _requestedCalm) {
      setState(() {
        _interrupted = false;
        _flightCalm = _requestedCalm;
      });
    }
  }

  @override
  void dispose() {
    _route?.removeStatusListener(_onStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animation = _quiet || _interrupted
        ? kAlwaysCompleteAnimation
        : _route ?? kAlwaysCompleteAnimation;
    final calm = _flightCalm;
    return AnimatedBuilder(
      animation: animation,
      child: widget.child,
      builder: (context, surface) {
        final t = animation.value.clamp(0.0, 1.0);
        // Даже на последнем кадре дерево остаётся тем же: поля не теряют
        // фокус, контроллер и черновик при завершении или отключении эффекта.
        final q = 1 - t;
        // Короткое сжатие мягко расправляется вокруг центра, без второго
        // смещения макета или повторной анимации вложенных полей.
        final displacement = calm
            ? q * q * q * (1 + 3 * t)
            : math.exp(-4.4 * t) *
                  q *
                  q *
                  (math.cos(7.5 * t) + (6.4 / 7.5) * math.sin(7.5 * t));
        // The small cross-axis response reads as one surface changing
        // tension, not a series of independently scaling controls. The
        // envelope and its velocity are zero at both route endpoints.
        final tension = calm ? 0.0 : 16 * t * t * q * q;
        return Transform.translate(
          offset: Offset(0, (calm ? 2 : 7) * displacement),
          child: Transform.scale(
            scaleX: 1 - (calm ? .01 : .052) * displacement + .022 * tension,
            scaleY: 1 - (calm ? .015 : .078) * displacement - .034 * tension,
            child: surface,
          ),
        );
      },
    );
  }
}

/// Bounded, damped travel for the route, not a second animated panel.
/// Dragging remains 1:1: ModalBottomSheet owns pointer tracking and blends
/// the release curve from its current drag position.
class _SheetTravel extends Curve {
  const _SheetTravel({this.exiting = false});
  final bool exiting;
  @override
  double transformInternal(double t) {
    final x = exiting ? 1 - t : t;
    final q = 1 - x;
    // Tangent-flat at lift and landing; the stronger early recovery puts
    // the sheet within reach sooner, without ever leaving its viewport.
    final remaining = math.exp(-4.45 * x) * q * q * (1 + 6.45 * x);
    return exiting ? remaining : 1 - remaining;
  }
}

/// Only screen chrome can have translucent material. Form controls in a
/// modal route use a solid tonal fill, while retaining focus/error indicators.
Widget _opaqueOverlayInputs(BuildContext context, Widget child) {
  final theme = Theme.of(context);
  return Theme(
    data: theme.copyWith(
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        fillColor: context.cs.surfaceContainerHighest,
      ),
    ),
    child: child,
  );
}

// Read the live Route, not ModalRoute.isCurrentOf's frame-delivered flag:
// a first synchronous Navigator.push already makes its source non-current.
// A *current child sheet* and a Navigator's own route-less context remain valid.
bool _coveredSheetSource(BuildContext context) =>
    !context.mounted || (ModalRoute.of(context)?.isCurrent == false);

// A route stays mounted during its dismissal. A rapid second callback must
// not pop the route underneath or replay an action which already committed.
bool popCurrentJournalOverlay<T extends Object?>(
  BuildContext context, [
  T? value,
]) {
  if (!context.mounted || ModalRoute.of(context)?.isCurrent != true)
    return false;
  Navigator.of(context).pop<T>(value);
  return true;
}

/// На телефоне — модальная шторка снизу, на планшете и ПК — диалог по центру.
Future<T?> showAdaptiveSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  bool allowDragDismiss = true,
}) {
  if (_coveredSheetSource(context)) return Future<T?>.value();
  final size = MediaQuery.sizeOf(context);
  final dialog = _usesDialog(size);
  final timing = _quietOverlay(context)
      ? AnimationStyle.noAnimation
      : AnimationStyle(
          duration: Motion.page,
          reverseDuration: Motion.medium,
          curve: dialog
              ? Motion.decelerate
              : Motion.level == 1
              ? Motion.standard
              : const _SheetTravel(),
          reverseCurve: dialog || Motion.level == 1
              ? Motion.standard
              : const _SheetTravel(exiting: true),
        );
  if (dialog) {
    return showDialog<T>(
      animationStyle: timing,
      context: context,
      barrierColor: context.cs.scrim.withValues(alpha: .32),
      builder: (ctx) {
        final current = MediaQuery.sizeOf(ctx);
        final compact = isShortLandscape(current);
        return _DialogArrival(
          child: Dialog(
            backgroundColor: ctx.cs.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            insetPadding: compact
                ? const JournalInsets.symmetric(horizontal: 20, vertical: 8)
                : const JournalInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 560,
                maxHeight: current.height * (compact ? .96 : .9),
              ),
              child: _SheetPresentation(
                dialog: true,
                child: _opaqueOverlayInputs(ctx, Builder(builder: builder)),
              ),
            ),
          ),
        );
      },
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    enableDrag: false,
    showDragHandle: false,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 640),
    barrierColor: context.cs.scrim.withValues(alpha: .32),
    sheetAnimationStyle: timing,
    builder: (context) => JournalDetents(
      allowDragDismiss: allowDragDismiss,
      child: _SheetPresentation(
        dialog: false,
        child: _opaqueOverlayInputs(context, Builder(builder: builder)),
      ),
    ),
  );
}

/// The sheet's existing route animation is also the coordinate of the
/// two material layers. A back gesture traverses the same path in reverse.
class _SheetLayer extends StatelessWidget {
  const _SheetLayer({required this.child, this.heading = false});
  final Widget child;
  final bool heading;

  @override
  Widget build(BuildContext context) {
    final enabled =
        MotionPolicy.levelOf(context) == 0 && !_quietOverlay(context);
    final route = enabled ? ModalRoute.of(context)?.animation : null;
    return AnimatedBuilder(
      animation: route ?? kAlwaysCompleteAnimation,
      child: child,
      builder: (context, content) {
        final t = route?.value ?? 1;
        final bow = 4 * t * (1 - t);
        final flex = bow * bow;
        final s = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
        return JointTension(
          pull: flex,
          child: Transform.translate(
            offset: heading
                ? Offset(-8 * s * flex, -3 * flex)
                : Offset(0, 17 * flex * (1.25 - t)),
            child: content,
          ),
        );
      },
    );
  }
}

/// Каркас шторки: заголовок, прокручиваемое содержимое и закреплённая нижняя панель.
class SheetScaffold extends StatefulWidget {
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
    this.scrollHeader = false,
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

  /// На коротких экранах длинный заголовок прокручивается вместе с формой.
  final bool scrollHeader;

  @override
  State<SheetScaffold> createState() => _SheetScaffoldState();
}

class _SheetScaffoldState extends State<SheetScaffold> {
  // The actual controls survive a portrait/landscape change and keep the
  // FocusNode already attached to the platform keyboard.
  final _fieldsKey = GlobalKey();
  final _searchKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final SheetScaffold(
      :title,
      :subtitle,
      :leading,
      :trailing,
      :footer,
      :pinned,
      :children,
      :fill,
      :adaptiveChrome,
      :scrollHeader,
    ) = widget;
    final size = MediaQuery.sizeOf(context);
    final short = isShortLandscape(size);
    final wide = _SheetPresentation.dialogOf(context);
    final pinnedLayout = adaptiveChrome;
    final keyboard = wide ? 0.0 : MediaQuery.viewInsetsOf(context).bottom;
    final safe = wide ? 0.0 : MediaQuery.paddingOf(context).bottom;
    // Клавиатура сдвигает всю шторку. Нижняя безопасная зона (жест «домой») остаётся внутри
    // прокручиваемой области: список доходит до самого края экрана и проезжает под индикатором,
    // а последний пункт останавливается над ним.
    final tail = keyboard > 0 ? 0.0 : safe;
    final hasFooter = footer != null;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final compactTitle = textScale >= 1.6 && size.width / textScale < 230;
    Widget heading({bool compact = false, bool preserveSubtitle = false}) =>
        _SheetLayer(
          heading: true,
          child: Padding(
            padding: compact
                ? const JournalInsets.fromLTRB(16, 4, 12, 6)
                : JournalInsets.fromLTRB(24, wide ? 20 : 4, 12, 12),
            child: Row(
              children: [
                // При крупном тексте значок не отнимает ширину у названия.
                // Действие справа и пояснение остаются доступны.
                if (leading != null && !compact && !compactTitle) ...[
                  leading,
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: compact || compactTitle
                              ? context.tt.titleMedium
                              : context.tt.headlineMedium,
                        ),
                      ),
                      if (subtitle != null && (!compact || preserveSubtitle))
                        Padding(
                          padding: const JournalInsets.only(top: 4),
                          child: Text(
                            subtitle,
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
        );
    Widget search({bool compact = false}) => Padding(
      padding: compact
          ? const JournalInsets.fromLTRB(16, 4, 16, 4)
          : const JournalInsets.fromLTRB(24, 4, 24, 8),
      child: KeyedSubtree(
        key: _searchKey,
        child: pinned ?? const SizedBox.shrink(),
      ),
    );
    final fields = _SheetLayer(
      child: Padding(
        key: _fieldsKey,
        padding: JournalInsets.fromLTRB(
          short ? 16 : 24,
          short ? 6 : 12,
          short ? 16 : 24,
          (short ? 8 : 16) + (hasFooter ? 0 : tail),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
    // A fixed heading and action can together exceed the medium detent.
    // Decide once for both heights. Reparenting as the finger crosses a
    // threshold would lose the scroll gesture and interrupt text editing.
    final mediumRoom = size.height * .5 - 52 - safe;
    final narrowDetent =
        !wide && (compactTitle || mediumRoom < 154 * textScale);
    final inlineHeading = (scrollHeader || narrowDetent) && !pinnedLayout;
    final result = EdgeFade(
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: inlineHeading
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 8),
                  heading(compact: short),
                  if (pinned != null) search(compact: short),
                  fields,
                ],
              )
            : fields,
      ),
    );
    Widget bottom({bool compact = false}) => Container(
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
    );

    Widget content() => Padding(
      padding: JournalInsets.only(bottom: keyboard),
      child: pinnedLayout
          ? LayoutBuilder(
              builder: (context, limits) {
                final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
                final compact =
                    short ||
                    limits.maxHeight < 210 + 54 * scale ||
                    limits.maxWidth / scale < 210;
                return CustomMultiChildLayout(
                  delegate: _PinnedSheetLayout(),
                  children: [
                    LayoutId(
                      id: _SheetSlot.heading,
                      child: LayoutBuilder(
                        builder: (_, box) {
                          if (box.maxHeight < 36) {
                            return const SizedBox.shrink();
                          }
                          return FittedBox(
                            alignment: AlignmentDirectional.topStart,
                            fit: BoxFit.scaleDown,
                            child: SizedBox(
                              width: box.maxWidth,
                              child: heading(compact: compact),
                            ),
                          );
                        },
                      ),
                    ),
                    if (pinned != null)
                      LayoutId(
                        id: _SheetSlot.search,
                        child: search(compact: compact),
                      ),
                    LayoutId(id: _SheetSlot.result, child: result),
                    if (hasFooter)
                      LayoutId(
                        id: _SheetSlot.footer,
                        child: bottom(compact: compact),
                      ),
                  ],
                );
              },
            )
          : Column(
              mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
              children: [
                if (!inlineHeading) heading(),
                if (!inlineHeading && pinned != null) search(),
                Flexible(
                  fit: fill ? FlexFit.tight : FlexFit.loose,
                  child: result,
                ),
                if (hasFooter) bottom(compact: short),
              ],
            ),
    );
    if (!short || adaptiveChrome) return content();
    // In landscape, keep the same scroll subtree while the keyboard opens
    // and closes. An adaptive reparent would discard a focused field.
    return Padding(
      padding: JournalInsets.only(bottom: keyboard),
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading(compact: true, preserveSubtitle: true),
            if (pinned != null) search(compact: true),
            fields,
            if (hasFooter) bottom(compact: true),
          ],
        ),
      ),
    );
  }
}

enum _SheetSlot { heading, search, result, footer }

/// Сначала измеряет поле и действие. Заголовок получает только оставшееся
/// место, поэтому различия метрик шрифтов не прячут закреплённые элементы.
class _PinnedSheetLayout extends MultiChildLayoutDelegate {
  _PinnedSheetLayout();

  @override
  void performLayout(Size size) {
    Size measure(_SheetSlot slot, double maximum) {
      return layoutChild(
        slot,
        BoxConstraints(
          minWidth: size.width,
          maxWidth: size.width,
          maxHeight: maximum,
        ),
      );
    }

    final hasFooter = hasChild(_SheetSlot.footer);
    final reservedFooter = hasFooter ? math.min(52.0, size.height / 2) : 0.0;
    final search = hasChild(_SheetSlot.search)
        ? measure(_SheetSlot.search, size.height - reservedFooter).height
        : 0.0;
    final footer = hasFooter
        ? measure(_SheetSlot.footer, size.height - search).height
        : 0.0;
    final remaining = math.max(0.0, size.height - search - footer);
    final reserve = math.min(64.0, remaining / 2);
    final heading = measure(_SheetSlot.heading, remaining - reserve).height;
    positionChild(_SheetSlot.heading, Offset.zero);
    if (hasChild(_SheetSlot.search)) {
      positionChild(_SheetSlot.search, Offset(0, heading));
    }
    final resultTop = heading + search;
    layoutChild(
      _SheetSlot.result,
      BoxConstraints.tightFor(
        width: size.width,
        height: math.max(0, size.height - resultTop - footer),
      ),
    );
    positionChild(_SheetSlot.result, Offset(0, resultTop));
    if (hasFooter) {
      positionChild(_SheetSlot.footer, Offset(0, size.height - footer));
    }
  }

  @override
  bool shouldRelayout(covariant _PinnedSheetLayout oldDelegate) => false;
}

/// Задаёт шторке со списком и поиском постоянную высоту: список меняется при вводе,
/// а сама шторка не должна «прыгать». Учитывает клавиатуру.
class SheetHeight extends StatelessWidget {
  const SheetHeight({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = _SheetPresentation.dialogOf(context);
    final keyboard = wide ? 0.0 : MediaQuery.viewInsetsOf(context).bottom;
    final base = (size.height * 0.74).clamp(380.0, 680.0).toDouble();
    return SizedBox(
      height: math.min(
        base + keyboard,
        math.max(0, size.height - (isShortLandscape(size) ? 30 : 80)),
      ),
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

AnimationStyle _alertMotion(BuildContext context) => _quietOverlay(context)
    ? AnimationStyle.noAnimation
    : AnimationStyle(
        duration: Motion.medium,
        reverseDuration: Motion.short,
        curve: Motion.decelerate,
        reverseCurve: Motion.standard,
      );

/// Solid route for form controls and alerts, with the established dialog timing.
Future<T?> showJournalDialog<T>(BuildContext context, WidgetBuilder builder) {
  if (_coveredSheetSource(context)) return Future<T?>.value();
  return showDialog<T>(
    context: context,
    animationStyle: _alertMotion(context),
    barrierColor: context.cs.scrim.withValues(alpha: .32),
    builder: (ctx) => _DialogArrival(
      child: _opaqueOverlayInputs(ctx, Builder(builder: builder)),
    ),
  );
}

Widget _alertGlyph(
  BuildContext context,
  IconData icon, {
  bool problem = false,
}) {
  final cs = context.cs;
  return ExcludeSemantics(
    child: Center(
      child: Container(
        width: 48,
        height: 48,
        decoration: ShapeDecoration(
          color: problem ? cs.errorContainer : cs.primaryContainer,
          shape: expressiveShape(JournalShape.softCookie),
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: 24,
          color: problem ? cs.onErrorContainer : cs.onPrimaryContainer,
        ),
      ),
    ),
  );
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = 'ОК',
  bool destructive = false,
  IconData? icon,
}) async {
  final r = await showJournalDialog<bool>(
    context,
    (ctx) => AlertDialog(
      scrollable: true,
      icon: _alertGlyph(
        ctx,
        icon ??
            (destructive
                ? Icons.delete_outline_rounded
                : Icons.help_outline_rounded),
        problem: destructive,
      ),
      title: Text(title),
      content: message == null ? null : Text(message),
      actionsOverflowButtonSpacing: 4,
      actions: [
        TextButton(
          onPressed: () => popCurrentJournalOverlay<bool>(ctx, false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(64, 48),
            backgroundColor: destructive ? ctx.cs.error : null,
            foregroundColor: destructive ? ctx.cs.onError : null,
          ),
          onPressed: () => popCurrentJournalOverlay<bool>(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return r ?? false;
}

Future<void> infoDialog(
  BuildContext context,
  String title,
  String message, {
  bool problem = false,
}) => showJournalDialog<void>(
  context,
  (ctx) => AlertDialog(
    scrollable: true,
    icon: _alertGlyph(
      ctx,
      problem ? Icons.error_outline_rounded : Icons.info_outline_rounded,
      problem: problem,
    ),
    title: Text(title),
    content: Text(message),
    actions: [
      FilledButton.tonal(
        onPressed: () => popCurrentJournalOverlay<void>(ctx),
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
}) => showJournalDialog<String>(
  context,
  (ctx) => _PromptDialog(title: title, hint: hint),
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
    popCurrentJournalOverlay<String>(context, v);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    actionsOverflowButtonSpacing: 4,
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
        onPressed: () => popCurrentJournalOverlay<void>(context),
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
String dayCaption(DateTime d, {DateTime? relativeTo}) {
  final r = relativeDay(d, relativeTo: relativeTo);
  return '$r, ${shortDate(d)}';
}
