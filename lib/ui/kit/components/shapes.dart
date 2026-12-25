import 'package:material_ui/material_ui.dart';

import '../animation/motion.dart';
import '../animation/tab_switcher.dart';

/// Фигуры Material 3 Expressive, используемые как визуальный язык Journal.
/// Полигоны предоставлены Material UI и кэшируются самим MaterialShapeBorder,
/// поэтому повторная отрисовка не создаёт новый Path на каждом кадре.
enum JournalShape {
  cookie,
  sunny,
  flower,
  pill,
  burst,
  clover,
  softCookie,
  squircle,
}

ShapeBorder expressiveShape(JournalShape shape) => switch (shape) {
  JournalShape.cookie => MaterialShapeBorder(
    shape: MaterialShapes.cookie9Sided,
  ),
  JournalShape.sunny => MaterialShapeBorder(
    shape: MaterialShapes.cookie12Sided,
  ),
  JournalShape.flower => MaterialShapeBorder(shape: MaterialShapes.flower),
  JournalShape.pill => const StadiumBorder(),
  JournalShape.clover => MaterialShapeBorder(shape: MaterialShapes.clover4Leaf),
  JournalShape.softCookie => MaterialShapeBorder(
    shape: MaterialShapes.cookie6Sided,
  ),
  JournalShape.squircle => MaterialShapeBorder(shape: MaterialShapes.square),
  JournalShape.burst => MaterialShapeBorder(shape: MaterialShapes.burst),
};

/// Two independent springs: geometry may overshoot, but color and opacity cannot.
class SpringSelection extends StatefulWidget {
  const SpringSelection({
    super.key,
    required this.selected,
    required this.builder,
  });
  final bool selected;
  final Widget Function(BuildContext, double spatial, double effects) builder;

  @override
  State<SpringSelection> createState() => _SpringSelectionState();
}

class _SpringSelectionState extends State<SpringSelection>
    with TickerProviderStateMixin {
  late final AnimationController _spatial = AnimationController.unbounded(
    vsync: this,
    value: widget.selected ? 1 : 0,
  );
  late final AnimationController _effects = AnimationController.unbounded(
    vsync: this,
    value: widget.selected ? 1 : 0,
  );

  bool get _enabled =>
      !context.reduceMotion &&
      TickerMode.valuesOf(context).enabled &&
      TabWorkMode.activeOf(context) &&
      (ModalRoute.isCurrentOf(context) ?? true);

  void _update() {
    final target = widget.selected ? 1.0 : 0.0;
    if (!_enabled) {
      _spatial.stop();
      _effects.stop();
      _spatial.value = target;
      _effects.value = target;
    } else {
      Motion.springTo(_spatial, target);
      Motion.springTo(_effects, target, spatial: false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_enabled) _update();
  }

  @override
  void didUpdateWidget(covariant SpringSelection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected || !_enabled) _update();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([_spatial, _effects]),
    builder: (context, _) => widget.builder(
      context,
      _spatial.value,
      _effects.value.clamp(0.0, 1.0).toDouble(),
    ),
  );

  @override
  void dispose() {
    _spatial.dispose();
    _effects.dispose();
    super.dispose();
  }
}
