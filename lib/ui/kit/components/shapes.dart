import 'package:material_ui/material_ui.dart';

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
