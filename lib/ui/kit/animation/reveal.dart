import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;

import 'package:material_ui/material_ui.dart';

import '../../../core/dates.dart';
import 'motion.dart';
import 'tab_switcher.dart';

/// Запоминает, какие записи (отметки, пропуски) появились уже после первого показа списка —
/// именно они должны плавно «въезжать», а не все сразу при открытии страницы.
class FreshTracker {
  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);
  static const Duration _window = Motion.freshWindow;

  final Map<String, DateTime> _first = {};
  bool _primed = false;

  /// Вызывается при сборке страницы со всеми id, которые сейчас есть в данных.
  void sync(Iterable<String> ids) {
    final live = ids.toSet();
    _first.removeWhere((id, _) => !live.contains(id));
    final now = journalNow();
    for (final id in live) {
      _first.putIfAbsent(id, () => _primed ? now : _epoch);
    }
    _primed = true;
  }

  /// Запись только что добавлена (или восстановлена кнопкой «Отменить»).
  bool isFresh(String id) {
    final t = _first[id];
    return t != null && journalNow().difference(t) < _window;
  }
}

/// Плавное появление элемента списка: высота раскрывается, содержимое проявляется.
/// Соседние элементы раздвигаются постепенно, а не перескакивают.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.animate, required this.child});

  /// Играть анимацию при создании. Для уже существующих записей — false.
  final bool animate;
  final Widget child;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    value: 1,
  );
  late final Animation<double> _size = _c.drive(
    CurveTween(curve: Motion.defaultEffects),
  );
  late final Animation<double> _fade = _c.drive(
    CurveTween(curve: const Interval(.04, .76, curve: Curves.easeOut)),
  );
  bool _entered = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animate =
        widget.animate &&
        !context.reduceMotion &&
        TickerMode.valuesOf(context).enabled;
    if (!animate) {
      _c.value = 1;
    } else if (!_entered) {
      _c.duration = context.motion(Motion.medium);
      _c.forward(from: 0);
    }
    _entered = true;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizeTransition(
    sizeFactor: _size,
    alignment: Alignment.topCenter,
    child: FadeTransition(opacity: _fade, child: widget.child),
  );
}

/// Исходящее дерево остаётся только картинкой. Даже при серии быстрых
/// изменений оно не получает фокус, события и не проходит в семантику.
Widget _outgoing(Widget child) => IgnorePointer(
  child: ExcludeSemantics(
    child: ExcludeFocus(child: TickerMode(enabled: false, child: child)),
  ),
);

Widget _transitionLayout(
  Widget? current,
  List<Widget> previous,
  AlignmentGeometry alignment,
) {
  if (current == null) {
    return previous.isEmpty
        ? const SizedBox.shrink()
        : _outgoing(previous.last);
  }
  return Stack(
    clipBehavior: Clip.none,
    fit: StackFit.passthrough,
    children: [
      if (previous.isNotEmpty)
        Positioned.fill(
          child: OverflowBox(
            alignment: alignment,
            minHeight: 0,
            maxHeight: double.infinity,
            child: _outgoing(previous.last),
          ),
        ),
      current,
    ],
  );
}

/// Плавно меняет размер блока, когда внутри появляется или исчезает содержимое.
/// Внутренним элементам нужны разные [Key], чтобы смена была заметна.
class Smooth extends StatelessWidget {
  const Smooth({super.key, required this.child, this.duration});
  final Widget child;

  /// По умолчанию [Motion.short].
  final Duration? duration;

  @override
  Widget build(BuildContext context) {
    final d = context.motion(duration ?? Motion.short);
    if (d == Duration.zero) return child;
    return MotionSize(
      duration: d,
      curve: Motion.defaultEffects,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: d,
        switchInCurve: Motion.fadeIn,
        switchOutCurve: Motion.fadeOut,
        transitionBuilder: (child, anim) =>
            FadeTransition(opacity: anim, child: child),
        layoutBuilder: (current, previous) =>
            _transitionLayout(current, previous, Alignment.topCenter),
        child: child,
      ),
    );
  }
}

/// Смена содержимого на месте (заголовок, подпись, текст кнопки): старое растворяется, новое проявляется
/// и чуть всплывает. Размер блока не анимируется. Новому содержимому нужен другой [Key].
class Swap extends StatelessWidget {
  const Swap({
    super.key,
    required this.child,
    this.alignment = Alignment.centerLeft,
    this.duration,
  });
  final Widget child;
  final AlignmentGeometry alignment;

  /// По умолчанию [Motion.short].
  final Duration? duration;

  static final Tween<Offset> _rise = Tween<Offset>(
    begin: const Offset(0, 0.10),
    end: Offset.zero,
  );

  @override
  Widget build(BuildContext context) => context.reduceMotion
      ? child
      : AnimatedSwitcher(
          duration: context.motion(duration ?? Motion.short),
          switchInCurve: Motion.fadeIn,
          switchOutCurve: Motion.fadeOut,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: Motion.level == 1
                ? child
                : SlideTransition(
                    position: anim.drive(_rise),
                    transformHitTests: false,
                    child: child,
                  ),
          ),
          layoutBuilder: (current, previous) =>
              _transitionLayout(current, previous, alignment),
          child: child,
        );
}

/// Число, которое плавно «досчитывается» до нового значения (средний балл, часы).
class AnimatedNumber extends StatelessWidget {
  const AnimatedNumber({
    super.key,
    required this.value,
    required this.format,
    this.style,
  });
  final double value;
  final String Function(double) format;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final baseStyle = style ?? DefaultTextStyle.of(context).style;
    final steadyStyle = baseStyle.copyWith(
      fontFeatures: [
        ...?baseStyle.fontFeatures,
        const FontFeature.tabularFigures(),
      ],
    );
    return Semantics(
      label: format(value),
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value),
        duration: context.motion(Motion.long),
        curve: Motion.defaultEffects,
        builder: (context, v, _) => Text(format(v), style: steadyStyle),
      ),
    );
  }
}

/// Мягкое появление элемента при первом показе: проявляется и всплывает снизу.
/// Элементы списка появляются каскадом — чем ниже, тем чуть позже ([index], не больше 4 шагов).
/// Если в системе отключены анимации, элемент показывается сразу.
class Appear extends StatefulWidget {
  const Appear({
    super.key,
    required this.child,
    this.index = 0,
    this.offset = 0.12,
  });
  final Widget child;
  final int index;

  /// Насколько элемент «всплывает»: доля его высоты.
  final double offset;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    value: 1,
  );
  bool _entered = false;
  double _start = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animate =
        !context.reduceMotion && TickerMode.valuesOf(context).enabled;
    if (!animate) {
      _c.value = 1;
    } else if (!_entered) {
      final delay = Motion.stagger * widget.index.clamp(0, 4);
      _c.duration = delay + Motion.medium;
      _start = delay.inMicroseconds / _c.duration!.inMicroseconds;
      _c.forward(from: 0);
    }
    _entered = true;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _c.drive(CurveTween(curve: Interval(_start, 1)));
    final fade = progress.drive(
      CurveTween(curve: const Interval(0, .78, curve: Curves.easeOut)),
    );
    return FadeTransition(
      opacity: fade,
      alwaysIncludeSemantics: true,
      child: AnimatedBuilder(
        animation: progress,
        child: widget.child,
        builder: (context, child) => Transform.translate(
          offset: Offset(
            0,
            (widget.offset * 72).clamp(0.0, 12.0) *
                (1 - Motion.decelerate.transform(progress.value)),
          ),
          transformHitTests: false,
          child: child,
        ),
      ),
    );
  }
}

/// Лёгкое «вдавливание» при нажатии: элемент чуть уменьшается и пружинит обратно.
/// Не мешает нажатиям и смахиванию — только следит за пальцем.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.enabled = true,
    this.scale = 0.985,
  });
  final Widget child;
  final bool enabled;
  final double scale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  late final _scale = AnimationController.unbounded(vsync: this, value: 1);
  int? _pointer;
  Offset _start = Offset.zero;
  bool _enabled = false;

  void _sync() {
    _enabled =
        widget.enabled &&
        !context.reduceMotion &&
        TickerMode.valuesOf(context).enabled &&
        TabWorkMode.activeOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (!_enabled) {
      _pointer = null;
      _scale.value = 1;
    }
  }

  void _clear(int pointer) {
    if (_pointer != pointer) return;
    _pointer = null;
    Motion.springTo(_scale, 1, enabled: _enabled);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PressScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
    if (_pointer != null && widget.scale != oldWidget.scale) {
      Motion.springTo(_scale, widget.scale, enabled: _enabled);
    }
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: !_enabled
        ? null
        : (e) {
            if (_pointer != null || e.buttons != kPrimaryButton) return;
            _start = e.position;
            _pointer = e.pointer;
            Motion.springTo(_scale, widget.scale);
          },
    onPointerMove: (e) {
      if ((e.position - _start).distanceSquared > kTouchSlop * kTouchSlop) {
        _clear(e.pointer);
      }
    },
    onPointerUp: (e) => _clear(e.pointer),
    onPointerCancel: (e) => _clear(e.pointer),
    child: AnimatedBuilder(
      animation: _scale,
      child: widget.child,
      builder: (context, child) => Transform.scale(
        scale: _scale.value.clamp(.8, 1.15),
        transformHitTests: false,
        child: child,
      ),
    ),
  );
}
