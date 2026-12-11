import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// Разрешает фоновую работу только выбранной вкладке после передачи кадра.
class TabWorkMode extends InheritedWidget {
  const TabWorkMode({super.key, required this.active, required super.child});
  final bool active;

  static bool activeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TabWorkMode>()?.active ?? true;

  @override
  bool updateShouldNotify(TabWorkMode oldWidget) => active != oldWidget.active;
}

/// Fade-through для независимых разделов. Рисуется ровно одна вкладка,
/// а под ней всегда поверхность темы. Вкладки остаются смонтированными.
class TabSwitcher extends StatefulWidget {
  const TabSwitcher({
    super.key,
    required this.index,
    required this.children,
    this.enabled = true,
    this.animateSwitch = true,
  }) : assert(index >= 0 && index < children.length);

  final int index;
  final List<Widget> children;
  final bool enabled;
  final bool animateSwitch;

  @override
  State<TabSwitcher> createState() => _TabSwitcherState();
}

class _TabSwitcherState extends State<TabSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1,
  )..addListener(_onFrame);
  late int _paintedIndex = widget.index;
  int? _outgoing;
  double _fromOpacity = 1;
  double _handoff = 0;

  bool get _canAnimate =>
      widget.enabled && widget.animateSwitch && !context.reduceMotion;

  ({int index, double opacity}) _sample(int target) {
    final t = _controller.value;
    if (_outgoing case final int previous when t < _handoff) {
      final progress = Curves.easeIn.transform(t / _handoff);
      return (index: previous, opacity: _fromOpacity * (1 - progress));
    }
    final progress = Motion.decelerate.transform(
      ((t - _handoff) / (1 - _handoff)).clamp(0.0, 1.0),
    );
    return (
      index: target,
      opacity: lerpDouble(_outgoing == null ? _fromOpacity : 0, 1, progress)!,
    );
  }

  void _onFrame() {
    final visible = _sample(widget.index).index;
    if (visible == _paintedIndex) return;
    setState(() => _paintedIndex = visible);
  }

  void _settle() {
    _outgoing = null;
    _fromOpacity = 1;
    _handoff = 0;
    if (_controller.value != 1) _controller.value = 1;
    _paintedIndex = widget.index;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_canAnimate) _settle();
  }

  @override
  void didUpdateWidget(TabSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_canAnimate || widget.children.length != oldWidget.children.length) {
      _settle();
      return;
    }
    if (widget.index == oldWidget.index) return;

    // На повторном тапе стартуем с уже видимой страницы и её прозрачности.
    // Если пользователь вернулся к ней, просто восстанавливаем её видимость.
    final previous = _sample(oldWidget.index);
    final returning = previous.index == widget.index || previous.opacity == 0;
    _outgoing = returning ? null : previous.index;
    _fromOpacity = previous.opacity;
    final exit = returning ? 0 : (100 * previous.opacity).round().clamp(1, 100);
    final enter = returning
        ? (225 * (1 - previous.opacity)).round().clamp(1, 225)
        : 225;
    _handoff = exit / (exit + enter);
    _controller.duration = Motion.ms(exit + enter);
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            Offstage(
              key: ValueKey('tab-$i'),
              offstage: i != _paintedIndex,
              child: TabWorkMode(
                active:
                    widget.enabled && i == widget.index && i == _paintedIndex,
                child: TickerMode(
                  // Сроки и правила TickerMode остаются прежними: видимость
                  // работы часов не откладывает подготовку самой анимации.
                  enabled: widget.enabled && i == widget.index,
                  child: ExcludeFocus(
                    excluding: i != widget.index,
                    child: ExcludeSemantics(
                      excluding: i != widget.index || i != _paintedIndex,
                      child: IgnorePointer(
                        ignoring: i != widget.index || i != _paintedIndex,
                        child: AnimatedBuilder(
                          animation: i == _paintedIndex
                              ? _controller
                              : kAlwaysDismissedAnimation,
                          builder: (context, child) {
                            final sample = _sample(widget.index);
                            return Opacity(
                              opacity: i == sample.index ? sample.opacity : 0,
                              child: child,
                            );
                          },
                          child: RepaintBoundary(child: widget.children[i]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
