# Material 3 Expressive: историческая сверка beta.5

Это снимок возможностей пакета на момент beta.5, а не справочник по текущему коду. Действующие правила находятся в [STYLE.md](STYLE.md), фактическая зависимость — в [pubspec.yaml](../pubspec.yaml).

Проверка выполнена для фактически разрешённой версии `material_ui 1.11.1` при
ограничении `material_ui: ^1.5.0` из `pubspec.yaml`. Версия 1.5.0 в локальном
кэше отсутствовала; `flutter pub get` зафиксировал 1.11.1 в `pubspec.lock`.

| Возможность из плана | Результат аудита | Решение beta.5 |
|---|---|---|
| `MaterialShapes` / `RoundedPolygon` | Есть, экспортируется | Использовать нативные `MaterialShapes` через `shapes.dart` |
| `MaterialShapeBorder` | Есть, поддерживает morph и кэш пар фигур | Использовать для Cookie/Sunny/Flower/Burst |
| `NavigationBar` с индикатором 64×32 | Есть, параметры `indicatorColor`, `indicatorShape`, `height` | Настроить в `AppTheme` |
| `SegmentedButton` | Есть | Использовать для групп переключателей |
| `LoadingIndicator` | Не найден в 1.11.1 | Оставить собственный семантический fallback на `CircularProgressIndicator` |
| `ButtonGroup` / `ConnectedButtonGroup` | Не найден | Использовать `SegmentedButton` или `GroupTile` с тем же визуальным API |
| `FloatingToolbar`, `SplitButton`, `FabMenu` | Не найдены | Не добавлять лишнюю зависимость; оставить штатные M3-кнопки |
| Волнистый progress | Готового Expressive API нет | Реализовать в kit собственным painter с `RepaintBoundary` |

Референсы beta.5 применены в виде одного героя на экран, сильной типографической
иерархии, пастельных контейнеров на тёмных поверхностях, контраста круглых,
«печенье» и таблеточных форм, выразительного индикатора навигации и морфинга
фигур. Нативные компоненты используются там, где их API действительно есть;
остальные имеют локальные fallback-компоненты с теми же семантическими ролями.
