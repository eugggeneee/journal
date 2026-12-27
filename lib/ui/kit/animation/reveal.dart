import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;

import 'package:material_ui/material_ui.dart';

import '../../../core/dates.dart';
import 'contact_drive.dart';
import 'motion.dart';
import 'physical_motion.dart';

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
    CurveTween(curve: Motion.decelerate),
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
  void didUpdateWidget(covariant Reveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!widget.animate || context.reduceMotion) && _c.isAnimating)
      _c.value = 1;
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
  Widget build(BuildContext context) => _StableSwitch(
    duration: duration,
    alignment: Alignment.topCenter,
    resize: true,
    child: child,
  );
}

/// Смена содержимого на месте. Новый ключ обозначает действительно новое
/// содержимое; смена режима движения не должна пересоздавать живой элемент.
class Swap extends StatelessWidget {
  const Swap({
    super.key,
    required this.child,
    this.alignment = Alignment.centerLeft,
    this.duration,
  });
  final Widget child;
  final AlignmentGeometry alignment;
  final Duration? duration;
  @override
  Widget build(BuildContext context) => _StableSwitch(
    duration: duration,
    alignment: alignment,
    resize: false,
    child: child,
  );
}

class _StableSwitch extends StatefulWidget {
  const _StableSwitch({
    required this.child,
    required this.duration,
    required this.alignment,
    required this.resize,
  });
  final Widget child;
  final Duration? duration;
  final AlignmentGeometry alignment;
  final bool resize;
  @override
  State<_StableSwitch> createState() => _StableSwitchState();
}

class _StableSwitchState extends State<_StableSwitch> {
  GlobalKey _live = GlobalKey();

  @override
  void didUpdateWidget(_StableSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Each fading child owns a separate anchor; never share a GlobalKey with
    // its replacement. Policy changes alone keep the editor and its focus.
    if (!Widget.canUpdate(oldWidget.child, widget.child)) _live = GlobalKey();
  }

  @override
  Widget build(BuildContext context) {
    final live = KeyedSubtree(key: _live, child: widget.child);
    final d = TickerMode.valuesOf(context).enabled
        ? context.motion(widget.duration ?? Motion.short)
        : Duration.zero;
    final calm = MotionPolicy.levelOf(context) == 1;
    final switched = d == Duration.zero
        ? live
        : AnimatedSwitcher(
            duration: d,
            switchInCurve: Motion.fadeIn,
            switchOutCurve: Motion.fadeOut,
            transitionBuilder: (child, anim) {
              // Retain state only for the current subtree. The outgoing copy is
              // paint-only; don't reparent a formerly live semantic/focus node
              // into it (some render objects retain their last semantics node).
              final content = Builder(
                builder: (context) => TickerMode.valuesOf(context).enabled
                    ? child
                    : (child as KeyedSubtree).child,
              );
              return FadeTransition(
                opacity: anim,
                child: widget.resize
                    ? content
                    : _ProfiledSlide(
                        animation: anim,
                        calm: calm,
                        child: content,
                      ),
              );
            },
            layoutBuilder: (current, previous) =>
                _transitionLayout(current, previous, widget.alignment),
            child: live,
          );
    return widget.resize
        ? MotionSize(
            duration: d,
            curve: Motion.decelerate,
            alignment: widget.alignment,
            child: switched,
          )
        : switched;
  }
}

/// Capture spatial style for each actual switcher entry. AnimatedSwitcher
/// rebuilds its transition wrapper even for the same child; a policy change
/// during the flight must not instantaneously remove its fractional travel.
class _ProfiledSlide extends StatefulWidget {
  const _ProfiledSlide({
    required this.animation,
    required this.calm,
    required this.child,
  });
  final Animation<double> animation;
  final bool calm;
  final Widget child;

  @override
  State<_ProfiledSlide> createState() => _ProfiledSlideState();
}

class _ProfiledSlideState extends State<_ProfiledSlide> {
  static final _rise = Tween<Offset>(
    begin: const Offset(0, .10),
    end: Offset.zero,
  );
  late bool _calm;

  @override
  void initState() {
    super.initState();
    _calm = widget.calm;
    widget.animation.addStatusListener(_status);
  }

  void _status(AnimationStatus status) {
    // At rest every spatial profile is exactly zero; the next departure may
    // use the newest policy without changing the last visible pose.
    if (status == AnimationStatus.completed && _calm != widget.calm) {
      setState(() => _calm = widget.calm);
    }
  }

  @override
  void didUpdateWidget(_ProfiledSlide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      oldWidget.animation.removeStatusListener(_status);
      widget.animation.addStatusListener(_status);
      _calm = widget.calm;
    } else if (widget.animation.isCompleted || widget.animation.value == 1) {
      _calm = widget.calm;
    }
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_status);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SlideTransition(
    position: _calm
        ? const AlwaysStoppedAnimation(Offset.zero)
        : widget.animation.drive(_rise),
    transformHitTests: false,
    child: widget.child,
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
      child: MotionValue(
        target: value,
        domain: MotionDomain.effects,
        speed: MotionSpeed.slow,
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
  void didUpdateWidget(covariant Appear oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (context.reduceMotion && _c.isAnimating) _c.value = 1;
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

/// Длинное плечо капсулы при нажатии становится короче, а маленький радиус
/// стыка мягко раскрывается. Меняется только контур, не метрики текста и ряда.
BorderRadius contactCorners(BorderRadius rest, double pressure) {
  if (pressure == 0) return rest;
  // Пружине оставляем короткий упругий возврат без излома скорости на 0 и 1.
  final t = pressure < 0
      ? pressure / (1 - pressure / .12)
      : pressure > 1
      ? 1 + (pressure - 1) / (1 + (pressure - 1) / .12)
      : pressure;
  // A radius of 100 means "cap". Merely shrinking it to 50 still
  // rasterizes as the same full stadium on a 48 dp button.
  double shoulder(double r, double target) {
    // Radii can themselves be in flight while pressure changes.
    final small = (1 - (r - 8) / 14).clamp(0.0, 1.0);
    final stop = target + (18 - target) * small * small * (3 - 2 * small);
    final cap = ((r - 24) / 38).clamp(0.0, 1.0);
    final fold = t * (1 + (1 - t) * cap * cap * (3 - 2 * cap));
    return (r + (stop - r) * fold).clamp(0, double.infinity);
  }

  Radius deform(Radius r) =>
      Radius.elliptical(shoulder(r.x, 6), shoulder(r.y, 10));
  return BorderRadius.only(
    topLeft: deform(rest.topLeft),
    topRight: deform(rest.topRight),
    bottomLeft: deform(rest.bottomLeft),
    bottomRight: deform(rest.bottomRight),
  );
}

/// Lateral strain from a parent route or a mode handoff. Only ink
/// consumers listen; the body of the row and its focus stay in place.
class JointTension extends InheritedWidget {
  const JointTension({super.key, required this.pull, required super.child});
  final double pull;

  static BorderRadius shape(BuildContext context, BorderRadius rest) {
    final tension = context.dependOnInheritedWidgetOfExactType<JointTension>();
    final q = tension?.pull ?? 0;
    if (q == 0) return rest;
    final t = q.clamp(-1.0, 1.0);
    final head = Radius.elliptical(29 + t * 11, 23 + t * 5);
    final foot = Radius.elliptical(29 - t * 11, 23 - t * 5);
    return BorderRadius.lerp(
      rest,
      BorderRadiusDirectional.only(
        topStart: head,
        topEnd: foot,
        bottomStart: foot,
        bottomEnd: head,
      ).resolve(Directionality.of(context)),
      t * t,
    )!;
  }

  @override
  bool updateShouldNotify(JointTension old) => old.pull != pull;
}

/// Общая координата для контура карточки и её знака. Вложенное
/// содержимое не получает ни масштабирования, ни своего таймера.
class ContactSurface extends StatelessWidget {
  const ContactSurface({
    super.key,
    this.surfaceKey,
    required this.color,
    required this.radius,
    required this.child,
    this.enabled = true,
  });
  final Key? surfaceKey;
  final Color color;
  final BorderRadius radius;
  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) => PressScale.contour(
    enabled: enabled,
    builder: (context, pressure, body) => Material(
      key: surfaceKey,
      animationDuration: Duration.zero,
      clipBehavior: Clip.antiAlias,
      color: color,
      borderRadius: ContactInk.corners(
        context,
        JointTension.shape(context, radius),
        pressure,
      ),
      child: body,
    ),
    child: child,
  );
}

class ContactInk extends InheritedWidget {
  const ContactInk({
    super.key,
    required this.pressure,
    this.shear = 0,
    this.bias = 0,
    required super.child,
  });
  final double shear, bias;

  /// Roll the corner nearest the finger first. The opposite diagonal takes
  /// up the displaced contour. Nothing here changes the child's coordinates.
  static BorderRadius corners(
    BuildContext context,
    BorderRadius rest,
    double pressure,
  ) {
    final load = context.dependOnInheritedWidgetOfExactType<ContactInk>();
    if (load == null) return contactCorners(rest, pressure);
    final shear = load.shear;
    final bias = load.bias;
    if (pressure == 0 && shear == 0 && bias == 0) return rest;
    final base = contactCorners(rest, pressure);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    Radius roll(Radius r, double side, double vertical) {
      final corner = -side * vertical * (rtl ? -1 : 1);
      final wave = corner * (.55 * pressure + 1.6 * shear) - .68 * side * bias;
      final bend = wave / (1 + wave.abs());
      final shoulder = (r.x - 10).clamp(0.0, 12.0) / 12;
      final dx = (shoulder * 9 + 20) * bend;
      final dy = (shoulder * 3 + 12) * bend;
      double relax(double radius, double change) =>
          change >= 0 ? radius + change : radius * radius / (radius - change);
      return Radius.elliptical(relax(r.x, dx), relax(r.y, dy));
    }

    return BorderRadius.only(
      topLeft: roll(base.topLeft, -1, -1),
      topRight: roll(base.topRight, 1, -1),
      bottomLeft: roll(base.bottomLeft, -1, 1),
      bottomRight: roll(base.bottomRight, 1, 1),
    );
  }

  final double pressure;

  static ShapeBorder shapeOf(BuildContext context, ShapeBorder rest) {
    final p =
        context.dependOnInheritedWidgetOfExactType<ContactInk>()?.pressure ?? 0;
    if (p == 0) return rest;
    return ShapeBorder.lerp(
      rest,
      MaterialShapeBorder(shape: MaterialShapes.circle),
      .88 * p.clamp(0, 1),
    )!;
  }

  @override
  bool updateShouldNotify(ContactInk oldWidget) =>
      oldWidget.pressure != pressure ||
      oldWidget.shear != shear ||
      oldWidget.bias != bias;
}

/// Лёгкое «вдавливание» при нажатии: элемент чуть уменьшается и пружинит обратно.
/// Не мешает нажатиям и смахиванию — только следит за пальцем.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.enabled = true,
    this.scale = 0.985,
  }) : _contour = null;

  /// Пластика оболочки вместо масштабирования всего содержимого. Повторное
  /// касание и отпускание продолжают движение с текущей скорости.
  const PressScale.contour({
    super.key,
    required this.child,
    required ValueWidgetBuilder<double> builder,
    this.enabled = true,
  }) : _contour = builder,
       scale = 1;

  final Widget child;
  final bool enabled;
  final double scale;
  final ValueWidgetBuilder<double>? _contour;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  ContactDrive? _drive;
  int? _pointer;
  Offset _start = Offset.zero;

  void _clear(int pointer, {bool cancelled = true}) {
    if (_pointer != pointer) return;
    if (widget._contour != null) {
      _pointer = null;
      _drive!.release(cancelled: cancelled);
    } else {
      setState(() => _pointer = null);
    }
  }

  void _reset() {
    _pointer = null;
    _drive?.resetContact();
  }

  @override
  void dispose() {
    _drive?.dispose();
    super.dispose();
  }

  bool get _enabled =>
      widget.enabled &&
      !context.reduceMotion &&
      TickerMode.valuesOf(context).enabled &&
      (widget._contour == null || MotionPolicy.levelOf(context) == 0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_enabled) _reset();
  }

  @override
  void didUpdateWidget(PressScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_enabled || (widget._contour == null) != (oldWidget._contour == null))
      _reset();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _enabled;
    final down = enabled && _pointer != null;
    final contour = widget._contour;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: !enabled
          ? null
          : (e) {
              if (_pointer != null || e.buttons != kPrimaryButton) return;
              _start = e.position;
              if (contour != null) {
                _pointer = e.pointer;
                final width = context.size?.width ?? 0;
                _drive!.press(
                  strike: width > 0 ? 2 * e.localPosition.dx / width - 1 : 0,
                );
              } else {
                setState(() => _pointer = e.pointer);
              }
            },
      onPointerMove: (e) {
        if ((e.position - _start).distanceSquared > kTouchSlop * kTouchSlop) {
          _clear(e.pointer);
        }
      },
      onPointerUp: (e) => _clear(e.pointer, cancelled: false),
      onPointerCancel: (e) => _clear(e.pointer),
      child: contour != null
          ? AnimatedBuilder(
              animation: _drive ??= ContactDrive(this),
              child: widget.child,
              builder: (context, child) {
                final p = _drive!.value;
                return ContactInk(
                  pressure: p,
                  shear: _drive!.shear,
                  bias: _drive!.bias,
                  child: Builder(
                    builder: (context) => contour(context, p, child),
                  ),
                );
              },
            )
          : MotionValue(
              target: down ? widget.scale : 1,
              enabled: enabled,
              speed: MotionSpeed.fast,
              domain: down ? MotionDomain.effects : MotionDomain.spatial,
              child: widget.child,
              builder: (context, scale, child) => Transform.scale(
                scale: scale,
                transformHitTests: false,
                child: child,
              ),
            ),
    );
  }
}
