---
name: journal-native-ios
description: SwiftUI, WidgetKit, AppIntents, ActivityKit, App Group и нативное доказательство iPhone/iPad.
---

# SwiftUI, WidgetKit, AppIntents, ActivityKit, App Group и нативное доказательство iPhone/iPad

1. Сверьте фактическую генерацию платформенных файлов в `scripts/icons`, `scripts/acceptance` и текущий `.github/workflows/widget-probes.yml`. Не коммитьте сгенерированный `ios/`. Проверьте SDK и Xcode до применения новых Swift API.
2. Сохраняйте поддерживаемые виды и размеры виджетов; каждый экземпляр имеет независимые настройки. Системный редактор WidgetKit остаётся системным. Lock/StandBy не раскрывают имена, кабинеты, задачи или действие отслеживания; проверяйте экземпляр, а не только семейство.
3. Timeline, AppIntent, ActivityKit обрабатывают реальные границы и срок свежести снимка. Не запускайте отслеживание неявно. Общая App Group и подпись приложения/расширения обязательны для работы на устройстве.
4. Проверяйте Swift compile/typecheck и нативную матрицу iPhone/iPad отдельно. Отмечайте simulator, native renderer и физическую установку раздельно. Источники: [WidgetKit](https://developer.apple.com/documentation/widgetkit/developing-a-widgetkit-strategy), [конфигурация](https://developer.apple.com/documentation/widgetkit/making-a-configurable-widget).
