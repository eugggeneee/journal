import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

enum MotionSpeed { fast, normal, slow }

/// Spatial motion interpolates geometry; effect motion never overshoots.
class _SpringCurve extends Curve {
  const _SpringCurve(
    this.ratio,
    this.stiffness,
    this.seconds, {
    this.bounded = false,
  });
  final double ratio, stiffness, seconds;
  final bool bounded;

  @override
  double transformInternal(double t) {
    final omega = math.sqrt(stiffness);
    double position(double time) {
      final decay = math.exp(-ratio * omega * time);
      if (ratio >= 1) return 1 - decay * (1 + omega * time);
      final root = math.sqrt(1 - ratio * ratio);
      final phase = omega * root * time;
      return 1 - decay * (math.cos(phase) + ratio / root * math.sin(phase));
    }

    final value = position(t * seconds) / position(seconds);
    return bounded || ratio >= 1 ? value.clamp(0.0, 1.0) : value;
  }
}

/// The same zero-velocity trajectory used by TabSwitcher, with both
/// endpoints exact and no velocity discontinuity.
class _PageSpringCurve extends Curve {
  const _PageSpringCurve();

  @override
  double transformInternal(double t) {
    const rate = 6.5;
    final decay = math.exp(-rate);
    final positionCorrection = decay * (1 + rate);
    final velocityCorrection = -rate * rate * decay;
    final t2 = t * t;
    return 1 -
        math.exp(-rate * t) * (1 + rate * t) +
        positionCorrection * (3 * t2 - 2 * t2 * t) +
        velocityCorrection * (t2 * t - t2);
  }
}

class _BoundedSpring extends Simulation {
  _BoundedSpring(this.inner, this.start, this.end)
    : super(tolerance: inner.tolerance);
  final Simulation inner;
  final double start, end;

  @override
  double x(double time) =>
      inner.x(time).clamp(math.min(start, end), math.max(start, end));
  @override
  double dx(double time) {
    final value = inner.x(time);
    return value < math.min(start, end) || value > math.max(start, end)
        ? 0
        : inner.dx(time);
  }

  @override
  bool isDone(double time) => inner.isDone(time);
}

/// Единые длительности и кривые движения: все анимации приложения собраны из этих значений,
/// поэтому смена вкладок, карточек, шторок и счётчиков ощущается как одно целое.
///
/// Скорость задаёт настройка «Анимации»: выразительные (как задумано), спокойные (короче и тише)
/// и выключенные. Системная настройка «Убрать анимации» действует всегда.
class Motion {
  Motion._();

  static const refreshTick = Duration(seconds: 30);
  static const weekTick = Duration(minutes: 1);
  static const iconSync = Duration(milliseconds: 350);
  static const freshWindow = Duration(milliseconds: 900);
  static const wave = Duration(seconds: 2);
  static const restDayRotation = Duration(seconds: 24);
  static const quickHold = Duration(milliseconds: 260);
  static const undo = Duration(seconds: 5);
  static const note = Duration(seconds: 3);

  /// Режим анимаций: 0 — выразительные, 1 — спокойные, 2 — выключены. Выставляется из настроек.
  static int level = 0;

  /// Анимации отключены настройкой приложения или системой.
  static bool get off => level >= 2 || platformReducesMotion;

  /// iOS Reduce Motion and Android Remove Animations are separate flags.
  static bool get platformReducesMotion {
    final features =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    return features.disableAnimations || features.reduceMotion;
  }

  static double get _scale => level == 1 ? 0.7 : 1.0;

  /// Длительность в миллисекундах с учётом режима анимаций.
  static Duration ms(int value) => off
      ? Duration.zero
      : Duration(microseconds: (value * 1000 * _scale).round());

  /// Шаг каскада: на сколько позже появляется следующий элемент списка.
  static Duration get stagger => ms(22);

  /// Нажатие: быстрое «вдавливание».
  static Duration get press => ms(96);

  /// Мелкие отклики: смена цвета, значка, галочки.
  static Duration get short => ms(210);

  /// Основное движение: появление блоков, смена режима, раскрытие.
  static Duration get medium => ms(300);

  /// Крупные элементы: итоговые карточки, счётчики, шкалы.
  static Duration get long => ms(440);

  /// Переход между вкладками и крупные смены экрана.
  static Duration get page => ms(400);

  /// Единые физические токены Material 3 Expressive: масса 1.
  static Duration get dayPage => page;
  static const Curve dayPageCurve = _PageSpringCurve();
  static const Curve fastEffects = _SpringCurve(1, 3800, .16);
  static const Curve defaultEffects = _SpringCurve(1, 1600, .25);
  static const Curve slowEffects = _SpringCurve(1, 800, .36);
  static Curve get fastSpatial => level == 1
      ? const _SpringCurve(.9, 1400, .24, bounded: true)
      : const _SpringCurve(.6, 800, .42);
  static Curve get defaultSpatial => level == 1
      ? const _SpringCurve(.9, 700, .34, bounded: true)
      : const _SpringCurve(.8, 380, .46);
  static Curve get slowSpatial => level == 1
      ? const _SpringCurve(.9, 300, .5, bounded: true)
      : const _SpringCurve(.8, 200, .64);

  static const Curve standard = _SpringCurve(1, 1600, .15);
  static const Curve emphasized = slowEffects;
  static const Curve decelerate = standard;
  static const Curve sheet = Cubic(.25, .1, .25, 1);
  static const Curve accelerate = Cubic(.3, 0, .8, .15);
  static Curve get spring => defaultSpatial;
  static Curve get release => fastSpatial;
  static Curve get spatial => defaultSpatial;
  static const Curve effects = _SpringCurve(1, 3800, .098);

  static SpringDescription springDescription({
    MotionSpeed speed = MotionSpeed.fast,
    bool spatial = true,
  }) {
    final (ratio, stiffness) = !spatial
        ? switch (speed) {
            MotionSpeed.fast => (1.0, 3800.0),
            MotionSpeed.normal => (1.0, 1600.0),
            MotionSpeed.slow => (1.0, 800.0),
          }
        : level == 1
        ? switch (speed) {
            MotionSpeed.fast => (.9, 1400.0),
            MotionSpeed.normal => (.9, 700.0),
            MotionSpeed.slow => (.9, 300.0),
          }
        : switch (speed) {
            MotionSpeed.fast => (.6, 800.0),
            MotionSpeed.normal => (.8, 380.0),
            MotionSpeed.slow => (.8, 200.0),
          };
    return SpringDescription.withDampingRatio(
      mass: 1,
      stiffness: stiffness,
      ratio: ratio,
    );
  }

  /// При новом жесте сохраняем текущие позицию и скорость. Цвет, alpha,
  /// размеры layout остаются в границах; только пространственная форма
  /// выразительного режима может мягко перелететь конечное состояние.
  static void springTo(
    AnimationController controller,
    double target, {
    MotionSpeed speed = MotionSpeed.fast,
    bool spatial = true,
    bool enabled = true,
  }) {
    final start = controller.value;
    if (!enabled || off || (start == target && !controller.isAnimating)) {
      controller.value = target;
      return;
    }
    final description = springDescription(speed: speed, spatial: spatial);
    final bounded = !spatial || level == 1;
    final delta = target - start;
    final unit = math.max(1.0, delta.abs());
    var velocity = controller.velocity;
    if (bounded) {
      final direction = delta.sign;
      final limit =
          math.sqrt(description.stiffness / description.mass) * delta.abs();
      velocity = direction * (velocity * direction).clamp(0.0, limit);
    }
    final spring = ScrollSpringSimulation(
      description,
      start,
      target,
      velocity,
      tolerance: Tolerance(distance: unit * .0001, velocity: unit * .001),
    );
    controller.animateWith(
      bounded ? _BoundedSpring(spring, start, target) : spring,
    );
  }

  /// Смена формы элемента (капсула → мягкий прямоугольник при нажатии).
  static Duration get shape => ms(200);

  /// Морфинг фигур и форм из референсов Material 3 Expressive.
  static Duration get shapeMorph => ms(500);

  /// Fade-through: надпись или карточка начинает проявляться после ухода
  /// прежнего содержимого. Одинаковая длительность входа и выхода обязательна.
  static const Curve fadeIn = Interval(.36, 1, curve: decelerate);

  /// Уход получает Animation от 1 к 0. На границе .36 времени новый
  /// элемент ещё прозрачен, а старый уже невидим.
  static const Curve fadeOut = Interval(.64, 1, curve: Curves.easeIn);
}

extension MotionContext on BuildContext {
  /// Анимации отключены: настройкой приложения или системной настройкой «Убрать анимации».
  bool get reduceMotion => Motion.off || MediaQuery.disableAnimationsOf(this);

  /// Длительность с учётом отключённых анимаций: тогда смена происходит сразу.
  Duration motion(Duration d) => reduceMotion ? Duration.zero : d;
}

/// В выключенном режиме размеры меняются сразу, без анимации layout.
class MotionSize extends StatelessWidget {
  const MotionSize({
    super.key,
    required this.duration,
    required this.child,
    this.curve = Curves.linear,
    this.alignment = Alignment.center,
  });
  final Duration duration;
  final Widget child;
  final Curve curve;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) =>
      context.reduceMotion || duration == Duration.zero
      ? child
      : AnimatedSize(
          duration: duration,
          curve: curve,
          alignment: alignment,
          child: child,
        );
}
