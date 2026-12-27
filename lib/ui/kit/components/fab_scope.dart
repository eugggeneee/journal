import 'package:material_ui/material_ui.dart';

/// Сообщает прокручиваемым страницам, что нижняя область занята FAB.
/// Страница не знает, какая именно кнопка показана оболочкой.
class FabScope extends InheritedWidget {
  const FabScope({super.key, required this.hasFab, required super.child});

  final bool hasFab;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FabScope>()?.hasFab ?? false;

  @override
  bool updateShouldNotify(FabScope oldWidget) => hasFab != oldWidget.hasFab;
}
