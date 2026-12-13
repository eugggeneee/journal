import 'package:material_ui/material_ui.dart';

/// Невысокое альбомное окно требует компактной шапки и формы.
bool hasCompactLandscapeHeight(Size size) =>
    size.width > size.height && size.height < 560;

/// Короткому экрану оставляем место для кнопок и клавиатуры только там,
/// где это нужно независимо от устройства.
bool isShortLandscape(Size size) =>
    size.width >= 520 && hasCompactLandscapeHeight(size);

/// На iPad в альбомном окне используются те же панель и раскладка,
/// что и на iPhone. Узкое окно в многозадачности оставляет одну колонку.
bool usesExpandedIosLandscape(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.width > size.height &&
      size.height >= 560 &&
      Theme.of(context).platform == TargetPlatform.iOS;
}

bool usesLandscapeLayout(BuildContext context) =>
    isShortLandscape(MediaQuery.sizeOf(context)) ||
    usesExpandedIosLandscape(context);
