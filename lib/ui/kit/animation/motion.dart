import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Единые длительности и кривые движения: все анимации приложения собраны из этих значений,
/// поэтому смена вкладок, карточек, шторок и счётчиков ощущается как одно целое.
///
/// Скорость задаёт настройка «Анимации»: выразительные (как задумано), спокойные (короче и тише)
/// и выключенные. Системная настройка «Убрать анимации» действует всегда.
class Motion {
  Motion._();

  // Контакт, свободное движение и изменение размеров различаются.
  // ω в рад/с, ζ — доля критического затухания при единичной массе.
  static const contact = MotionSpring(38, .68);
  static const recoil = MotionSpring(32, .62);
  static const shoulder = MotionSpring(24, .68);
  static const light = MotionSpring(42, .71);
  static const regular = MotionSpring(30, .78);
  static const heavy = MotionSpring(24, .81);
  // Цифра опережает свой край. В спокойном режиме оба канала совпадают.
  static const digit = MotionSpring(18, .58);
  static const digitRim = MotionSpring(11.2, .56);
  static const digitCalm = MotionSpring(62, 1);
  static const navigation = SpringDescription(
    mass: 1,
    stiffness: 210,
    damping: 22,
  );
  static const navigationCalm = SpringDescription(
    mass: 1,
    stiffness: 625,
    damping: 50,
  );
  static const sheetSettle = SpringDescription(
    mass: 1,
    stiffness: 380,
    damping: 34,
  );
  static const groupExpansion = .15;

  static Duration buttonDuration(int level) => switch (level) {
    >= 2 => Duration.zero,
    1 => const Duration(milliseconds: 125),
    _ => const Duration(milliseconds: 180),
  };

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

  // Длительности по роли. У выхода короче путь, а отклик цифр
  // завершается только после остановки края глифа.
  static Duration get digitTravel => level == 1 ? short : ms(680);
  static Duration get actionIn => ms(280);
  static Duration get actionOut => ms(145);
  static Duration get deckIn => ms(354);
  static Duration get deckOut => ms(214);
  static Duration dayHeader(bool expanded) => ms(expanded ? 248 : 192);

  /// Перелистывание дней и основных разделов использует одну пару токенов.
  static Duration get dayPage => page;
  static const Curve onboardingCurve = Cubic(.19, .06, .23, 1);
  // Только для свободного декора. В начале и конце скорость равна нулю.
  static const Curve unfurl = _UnfurlCurve();
  static const Curve dayPageCurve = Cubic(0.26, 0.12, 0.30, 1);

  /// Обычное движение: мгновенный отклик и очень мягкая остановка (стандартная кривая Material 3).
  static const Curve standard = Cubic(0.25, 0.08, 0.30, 1);

  /// Выразительное движение Material 3 для крупных переходов: плавный разгон и плавная остановка.
  static const Curve emphasized = Curves.easeInOutCubicEmphasized;

  /// Появление крупных элементов (шторки, карточки): быстрый старт и очень мягкая остановка.
  static const Curve decelerate = Cubic(0.22, 0.24, 0.26, 1);

  // У полноэкранной шторки большой путь. Плавные края нужны и при
  // быстром возврате, когда Flutter проигрывает текущую кривую назад.
  static const Curve sheet = Cubic(0.25, 0.1, 0.25, 1);

  /// Уход элементов: плавный разгон, без остановки на выходе.
  static const Curve accelerate = Cubic(0.3, 0.0, 0.8, 0.15);

  /// Мягкая «пружинка» для маленьких элементов, которые появляются на месте: очень небольшой перелёт,
  /// без резкого отскока. Значение может ненамного выходить за 1, прозрачность ограничивают отдельно.
  static Curve get spring => level == 1 ? standard : const _UnfurlCurve(7.2);

  /// Отпускание нажатой карточки: то же мягкое возвращение с едва заметным перелётом.
  static Curve get release =>
      level == 1 ? standard : const Cubic(0.2, 1.06, 0.39, 1.0);

  /// Выразительное пространственное движение (Material 3 Expressive): перемещение и смена формы
  /// с лёгким перелётом, как у пружины. В спокойном режиме перелёта нет.
  static Curve get spatial =>
      level == 1 ? standard : const Cubic(0.24, 1.13, 0.39, 1.0);

  /// Выразительное движение «эффектов» (цвет, прозрачность): быстрое и без перелёта.
  static const Curve effects = Cubic(0.25, 0.20, 0.25, 1.0);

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

class MotionSpring {
  const MotionSpring(this.omega, this.ratio);
  final double omega;
  final double ratio;

  SpringDescription get description => SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: omega * omega,
    ratio: ratio,
  );
}

class _UnfurlCurve extends Curve {
  const _UnfurlCurve([this.frequency = 9]);
  final double frequency;

  @override
  double transformInternal(double t) {
    final rest = 1 - t;
    return 1 -
        rest *
            rest *
            math.exp(-3.4 * t) *
            (math.cos(frequency * t) +
                (5.4 / frequency) * math.sin(frequency * t));
  }
}

/// Publishes changes to the app-wide [Motion.level] to stable descendants.
/// Merely reading a static setting is not sufficient: an unchanged child may
/// mount with motion disabled, or hold a spring while the profile changes.
class MotionPolicy extends InheritedWidget {
  const MotionPolicy({super.key, required this.level, required super.child});
  final int level;

  static int levelOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MotionPolicy>()?.level ??
      Motion.level;

  @override
  bool updateShouldNotify(MotionPolicy oldWidget) => oldWidget.level != level;
}

/// While the global palette is already moving, local tint-only transitions
/// paint its sample directly instead of starting one more color tween per frame.
class PalettePaintScope extends InheritedWidget {
  const PalettePaintScope({
    super.key,
    required this.direct,
    required super.child,
  });
  final bool direct;

  static bool directOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PalettePaintScope>()?.direct ??
      false;

  @override
  bool updateShouldNotify(PalettePaintScope oldWidget) =>
      oldWidget.direct != direct;
}

extension MotionContext on BuildContext {
  /// Анимации отключены: настройкой приложения или системной настройкой «Убрать анимации».
  bool get reduceMotion {
    // Subscribe to every inherited source before combining it. Short-circuiting
    // when the app is Off would leave a cached control asleep on re-enable.
    final level = MotionPolicy.levelOf(this);
    final disabled = MediaQuery.maybeDisableAnimationsOf(this) ?? false;
    final accessible = MediaQuery.maybeAccessibleNavigationOf(this) ?? false;
    return level >= 2 || Motion.platformReducesMotion || disabled || accessible;
  }

  /// Длительность с учётом отключённых анимаций: тогда смена происходит сразу.
  Duration motion(Duration d) => reduceMotion ? Duration.zero : d;

  /// Use for color-only effects, not geometry/press/scroll motion.
  Duration paletteMotion(Duration d) {
    final local = motion(d);
    final direct = PalettePaintScope.directOf(this);
    return direct ? Duration.zero : local;
  }
}

/// В выключенном режиме размеры меняются сразу, без анимации layout.
class MotionSize extends StatefulWidget {
  const MotionSize({
    super.key,
    required this.duration,
    required this.child,
    this.curve = Motion.standard,
    this.alignment = Alignment.center,
  });
  final Duration duration;
  final Widget child;
  final Curve curve;
  final AlignmentGeometry alignment;

  @override
  State<MotionSize> createState() => _MotionSizeState();
}

class _MotionSizeState extends State<MotionSize> {
  // AnimatedSize cannot settle an existing controller just by changing its
  // duration. When the wrapper goes away, carry the *live* subtree with it.
  final _anchor = GlobalKey();
  @override
  Widget build(BuildContext context) {
    final live = KeyedSubtree(key: _anchor, child: widget.child);
    if (context.reduceMotion ||
        !TickerMode.valuesOf(context).enabled ||
        widget.duration == Duration.zero)
      return live;
    return AnimatedSize(
      duration: widget.duration,
      curve: widget.curve,
      alignment: widget.alignment,
      child: live,
    );
  }
}
