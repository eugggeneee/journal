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

/// Горизонтальная передача кадра, как при перелистывании дней расписания.
/// Вкладки остаются смонтированными, но в переходе не получают ввод.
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
  late final AnimationController _controller = AnimationController(vsync: this)
    ..addStatusListener(_onStatus);
  late final _visited = <int>{widget.index};
  late Map<int, double> _start = {widget.index: 0};
  double _travel = 0;
  bool _moving = false;

  bool get _canAnimate =>
      widget.enabled &&
      TickerMode.valuesOf(context).enabled &&
      !context.reduceMotion;

  double get _shift =>
      _travel * Motion.dayPageCurve.transform(_controller.value);

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _moving) {
      setState(_settle);
    }
  }

  void _settle() {
    _controller.stop();
    _moving = false;
    _travel = 0;
    _start = {widget.index: 0};
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_canAnimate) _settle();
  }

  @override
  void didUpdateWidget(TabSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    _visited.removeWhere((i) => i >= widget.children.length);
    _visited.add(widget.index);
    if (!_canAnimate || widget.children.length != oldWidget.children.length) {
      _settle();
      return;
    }
    if (widget.index == oldWidget.index) return;

    // На новом тапе сохранить геометрию уже видимых страниц. Если цель ещё
    // не видна, поместить её сразу рядом с видимым краем без показа других
    // разделов. При возврате к уже видимой вкладке она разворачивается
    // со своей текущей позиции.
    final previousShift = _shift;
    final offsets = {
      for (final entry in _start.entries)
        if ((entry.value - previousShift).abs() < 1)
          entry.key: entry.value - previousShift,
    };
    if (offsets.isEmpty) offsets[oldWidget.index] = 0;
    if (!offsets.containsKey(widget.index)) {
      final forward = widget.index > oldWidget.index;
      final edge = offsets.values.reduce(
        (a, b) => forward ? (a > b ? a : b) : (a < b ? a : b),
      );
      offsets[widget.index] = edge + (forward ? 1 : -1);
    }
    final travel = offsets[widget.index]!;
    if (travel == 0) {
      _settle();
      return;
    }
    _start = offsets;
    _travel = travel;
    _moving = true;
    // A reversal can cover just a few pixels. A third, new destination
    // can be almost two widths away. Keep either from crawling or jumping.
    _controller.duration =
        Motion.dayPage * (0.50 + travel.abs() * 0.50).clamp(0.52, 1.50);
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < widget.children.length; i++)
              if (_visited.contains(i)) Offstage(
                key: ValueKey('tab-$i'),
                offstage: !_start.containsKey(i),
                child: TabWorkMode(
                  active: widget.enabled && i == widget.index && !_moving,
                  child: TickerMode(
                    enabled: widget.enabled && i == widget.index,
                    child: ExcludeFocus(
                      excluding: i != widget.index || _moving,
                      child: ExcludeSemantics(
                        excluding: i != widget.index || _moving,
                        child: IgnorePointer(
                          ignoring: i != widget.index || _moving,
                          child: AnimatedBuilder(
                            animation: _moving && _start.containsKey(i)
                                ? _controller
                                : kAlwaysDismissedAnimation,
                            builder: (context, child) => FractionalTranslation(
                              translation: Offset(
                                ((_start[i] ?? 0) - _shift) * direction,
                                0,
                              ),
                              child: child,
                            ),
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
}
