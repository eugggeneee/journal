import 'package:material_ui/material_ui.dart';

/// Фигуры Material 3 Expressive, используемые как визуальный язык Journal.
/// Полигоны предоставлены Material UI и кэшируются самим MaterialShapeBorder,
/// поэтому повторная отрисовка не создаёт новый Path на каждом кадре.
enum JournalShape { cookie, sunny, flower, pill, burst }

ShapeBorder expressiveShape(JournalShape shape) => switch (shape) {
  JournalShape.cookie => MaterialShapeBorder(shape: MaterialShapes.cookie9Sided),
  JournalShape.sunny => MaterialShapeBorder(shape: MaterialShapes.cookie12Sided),
  JournalShape.flower => MaterialShapeBorder(shape: MaterialShapes.flower),
  JournalShape.pill => const StadiumBorder(),
  JournalShape.burst => MaterialShapeBorder(shape: MaterialShapes.burst),
};
