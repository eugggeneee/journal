import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// Переключает вкладки, не пересоздавая страницы, позиции и поля ввода.
/// При прерывании продолжается от уже отрисованного состояния; в фоне
/// и при уменьшенном движении сразу показывает последнюю выбранную вкладку.
class TabSwitcher extends StatefulWidget {
  const TabSwitcher({
    super.key,
    required this.index,
    required this.children,
    this.enabled = true,
  }) : assert(index >= 0 && index < children.length);

  final int index;
  final List<Widget> children;
  final bool enabled;

  @override
  State<TabSwitcher> createState() => _TabSwitcherState();
}

class _TabSwitcherState extends State<TabSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1,
  )..addStatusListener(_finished);

  List<double> _fromWeights = [];
  List<double> _fromOffsets = [];

  bool get _canAnimate => widget.enabled && !context.reduceMotion;
  bool get _running => _fromWeights.isNotEmpty;

  void _finished(AnimationStatus status) {
    if (status != AnimationStatus.completed || !_running || !mounted) return;
    setState(_clear);
  }

  void _clear() {
    _fromWeights = [];
    _fromOffsets = [];
  }

  void _settle() {
    if (!_running) return;
    _controller.stop();
    _clear();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_canAnimate) _settle();
  }

  double _progress() => Motion.effects.transform(_controller.value);
  double _weight(int i, double time, int selected) =>
      lerpDouble(_fromWeights[i], i == selected ? 1 : 0, time)!;
  double _offset(int i, double time) => lerpDouble(_fromOffsets[i], 0, time)!;

  @override
  void didUpdateWidget(TabSwitcher old) {
    super.didUpdateWidget(old);
    if (!_canAnimate) {
      _settle();
      return;
    }
    if (widget.index == old.index &&
        widget.children.length == old.children.length) {
      return;
    }
    // Семплируем предыдущий переход с его прежней конечной вкладкой.
    // У уже видимой страницы ни прозрачность, ни координата не скачут.
    final running = _running;
    final time = running ? _progress() : 1.0;
    final length = widget.children.length;
    final weights = List<double>.generate(
      length,
      (i) => running && i < _fromWeights.length
          ? _weight(i, time, old.index)
          : (i == old.index ? 1 : 0),
    );
    final previous = weights.fold(0.0, (sum, weight) => sum + weight);
    if (previous <= 0) {
      _settle();
      return;
    }
    final direction = widget.index >= old.index ? 1.0 : -1.0;
    final slide = Motion.level == 1 ? 0.0 : 22.0;
    final offsets = List<double>.generate(length, (i) {
      if (weights[i] > 0) {
        return running && i < _fromOffsets.length ? _offset(i, time) : 0;
      }
      return i == widget.index ? slide * direction : 0;
    });
    _fromWeights = [for (final weight in weights) weight / previous];
    _fromOffsets = offsets;
    _controller.duration = Motion.page;
    _controller.forward(from: 0);
  }

  double _opacity(int i, double time) {
    // Вес слоя не равен opacity в обычном стеке. Нормализация относительно
    // уже нарисованных нижних вкладок даёт суммарно непрозрачную поверхность,
    // а не 50% × 50% с просвечивающим фоном на середине.
    final weight = _weight(i, time, widget.index);
    if (weight <= 0) return 0;
    var lower = 0.0;
    for (var j = 0; j < i; j++) {
      lower += _weight(j, time, widget.index);
    }
    return weight / (lower + weight);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            Offstage(
              key: ValueKey('tab-$i'),
              offstage:
                  i != widget.index && (!_running || _fromWeights[i] <= 0),
              child: TickerMode(
                enabled: widget.enabled && i == widget.index,
                child: ExcludeFocus(
                  excluding: i != widget.index,
                  child: ExcludeSemantics(
                    excluding: i != widget.index,
                    child: IgnorePointer(
                      ignoring: i != widget.index,
                      child: AnimatedBuilder(
                        animation: _controller,
                        child: RepaintBoundary(child: widget.children[i]),
                        builder: (context, child) {
                          final time = _running ? _progress() : 1.0;
                          return Transform.translate(
                            offset: Offset(
                              _running ? rtl * _offset(i, time) : 0,
                              0,
                            ),
                            child: Opacity(
                              opacity: _running
                                  ? _opacity(i, time)
                                  : (i == widget.index ? 1 : 0),
                              child: child,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
