---
name: journal-native-ios
description: SwiftUI, ActivityKit, безопасное отслеживание и проверки iPhone/iPad.
---

# SwiftUI, ActivityKit, безопасное отслеживание и проверки iPhone/iPad.

1. Сверьте генерацию в `scripts/icons` и нативные проверки `native-app.yml`. Не коммитьте сгенерированный `ios/`. Проверьте SDK и Xcode до применения новых Swift API.
2. Live Activity начинает работу только после явного действия. Проверяйте границы текущего сегмента, срок свежести, отзыв окна и остановку.
3. Сохраняйте идентификатор Runner, точное расширение JournalTracking и согласованность версии/сборки; не передавайте личные записи через системную поверхность.
4. Проверяйте Swift compile/typecheck и нативный запуск на iPhone и iPad. Отдельно указывайте симулятор и физическую установку. Документация: [ActivityKit](https://developer.apple.com/documentation/activitykit).
