import 'package:material_ui/material_ui.dart';

/// Невысокое альбомное окно требует компактной шапки и одной смысловой панели.
bool hasCompactLandscapeHeight(Size size) =>
    size.width > size.height && size.height < 560;

/// Для боковой навигации и разнесения блоков по колонкам нужна ещё и ширина.
/// Узкое окно в альбомной ориентации оставляет нижнюю панель и одну колонку.
bool isShortLandscape(Size size) =>
    size.width >= 520 && hasCompactLandscapeHeight(size);
