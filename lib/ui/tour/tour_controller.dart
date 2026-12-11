import 'package:material_ui/material_ui.dart';

import 'tour_steps.dart';

typedef TourPrepare = Future<bool> Function(TourTarget target);

/// Подсказка слушает реальные действия, не посылая синтетические касания.
class TourController extends ChangeNotifier {
  TourController({required this.prepare, required this.onFinished});
  final TourPrepare prepare;
  final ValueChanged<bool> onFinished;
  List<TourStep> _available = const [];
  int _index = 0;
  int _generation = 0;
  bool _active = false;
  bool _busy = false;
  final _practiced = <TourTarget>{};

  bool get active => _active;
  bool get busy => _busy;
  TourStep? get step =>
      _active && _available.isNotEmpty ? _available[_index] : null;
  int get index => _index;
  int get count => _available.length;
  bool get isLast => index + 1 >= count;
  bool get practiced => _practiced.contains(step?.target);

  void report(TourTarget target) {
    if (!active || busy || step?.target != target) return;
    if (_practiced.add(target)) notifyListeners();
  }

  Future<void> start({Iterable<TourTarget> omit = const []}) async {
    if (_active) return;
    _available = [
      for (final step in TourStep.all)
        if (!omit.contains(step.target)) step,
    ];
    if (_available.isEmpty) return;
    _index = 0;
    _practiced.clear();
    _active = true;
    await _move(0, 1);
  }

  Future<void> next() async {
    if (!active || busy) return;
    if (isLast) {
      close(completed: true);
      return;
    }
    await _move(_index + 1, 1);
  }

  Future<void> back() async {
    if (!active) return;
    if (_index == 0) {
      close();
      return;
    }
    if (busy) return;
    await _move(_index - 1, -1);
  }

  Future<void> _move(int candidate, int direction) async {
    final generation = ++_generation;
    _busy = true;
    notifyListeners();
    while (candidate >= 0 && candidate < count) {
      final found = await prepare(_available[candidate].target);
      if (generation != _generation) return;
      if (found) {
        _index = candidate;
        _busy = false;
        notifyListeners();
        return;
      }
      _available.removeAt(candidate);
      if (_index >= candidate) _index = (_index - 1).clamp(0, count).toInt();
      if (direction < 0) candidate--;
    }
    if (_available.isEmpty || candidate < 0) {
      close();
    } else {
      close(completed: true);
    }
  }

  void close({bool completed = false}) {
    if (!active) return;
    _generation++;
    _active = false;
    _busy = false;
    _available = const [];
    _index = 0;
    notifyListeners();
    onFinished(completed);
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }
}
