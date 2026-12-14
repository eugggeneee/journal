import 'package:material_ui/material_ui.dart';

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

  /// Перелистывание дней и основных разделов использует одну пару токенов.
  static Duration get dayPage => page;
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
  static Curve get spring =>
      level == 1 ? standard : const Cubic(0.22, 1.12, 0.41, 1.0);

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

/// Обрезает значение анимации до 0…1. Нужна, когда кривая с пружинкой ([Motion.spring]) выходит за 1,
/// а потребитель этого не допускает: прозрачность или другая кривая.
class UnitClamp extends Animatable<double> {
  const UnitClamp();

  @override
  double transform(double t) => t.clamp(0.0, 1.0).toDouble();
}

extension MotionAnimation on Animation<double> {
  /// Та же анимация, ограниченная диапазоном 0…1.
  Animation<double> get clamped => drive(const UnitClamp());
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
